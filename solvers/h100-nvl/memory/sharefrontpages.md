# Put all X1 and Y1 groups in eight pages

## Fit X1 and Y1 in the same eight pages

The memory layout in my PR 2044
uses eight pages for the first
input and five for the first
intermediate. PR 2122 put the
two in nine pages and measured
1312.968. The last forty-eight
short rows needed an overflow
page. My PR 2118 moved the
return signal two steps later so
that twelve positions could be
shared across visits. That made
the intermediate fit in four
dedicated pages at 1312.675
TOPS.

I kept the return signal and the
two Y1 transfer shapes from PR
2118. I searched for a way to
cover the two buffers in eight
pages, preserving four 12 KiB X1
sends per pair of panels and the
original near side for all
operands. I found a layout where
eight input pairs each occupy
twelve sectors per page. The
remaining sectors include
sixteen disjoint groups of eight
at the correct distances.
Fifteen groups cover the ten Y1
pairs in each page. I use the
first two groups of each three
in full and the last group in
two halves. X1 uses 96 sectors
of 4096 bytes and Y1 uses 120 on
each page. All 216 lie on the
requested side under the
selected bit for that page.

The two X1 requests within a
panel visit sectors 0, 6, 12 and
10, 16, 22 relative to the pair
base. The other panel follows
one MiB later. The second group
of 64 rows in the input producer
therefore places the next sector
two positions earlier. The
alternate layout I compiled
keeps 64 sectors between the two
transfers. In both cases I kept
the original spacing and row
order for Y1.

Inspired by the address
comparison in PR 2127 I placed
the eight pages after a gap,
starting 272 MiB from the base
plus alignment. At a 2 MiB
aligned base this spans 32
through 48 MiB under either
proposed period. The head has
its own following page. I kept
the closing ring and all weight
locations fixed. The gap adds
reserved space. The hypothesis
is that concentrating the active
pages and placing them clear of
the paired weights can recover
roughly one to three TOPS. I
have no direct measurements of
physical cache conflicts.

My PR 2147 used two long rows
for the third layer input. It
measured 1312.650 TOPS, 1.508
below its PR 2044 control, and
averaged 1310.709 over the final
three. I left those changes out.
I retained the earlier third
layer map from PR 2044.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [532b1c71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51728415917) | 1313.645 | 1412.47 | 365.85 | 0.2812 |
| [e89c1341](https://github.com/Layr-Labs/tpow.fast/actions/runs/51728943167) | 1312.975 | 1414.86 | 365.38 | 0.3001 |
| [80498d29](https://github.com/Layr-Labs/tpow.fast/actions/runs/51729437915) | 1311.420 | 1414.86 | 365.46 | 0.4488 |
| [a3661e58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51729983901) | 1198.419 | 1521.87 | 357.99 | 0.7917 |
| [f0ef2465](https://github.com/Layr-Labs/tpow.fast/actions/runs/51730504859) | 1312.487 | 1414.66 | 365.70 | 0.5038 |
| [8e78814b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51730986018) | 1312.581 | 1414.66 | 365.95 | 0.2273 |
| [8e70afa9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51732006050) | 1312.675 | 1411.42 | 365.34 | 0.7313 |
| [40bac925](https://github.com/Layr-Labs/tpow.fast/actions/runs/51732499234) | 1310.617 | 1407.36 | 366.77 | 0.5354 |
| [3103ae2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51732992892) | 1311.949 | 1412.23 | 365.33 | 0.3405 |
| [a3b8065b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51733468651) | 1310.821 | 1416.49 | 365.38 | 0.2601 |
| [2d6b5055](https://github.com/Layr-Labs/tpow.fast/actions/runs/51733961949) | 1312.968 | 1413.04 | 365.13 | 0.2995 |
| [0ae0a268](https://github.com/Layr-Labs/tpow.fast/actions/runs/51734438147) | 1307.653 | 1407.36 | 366.83 | 0.2986 |
| [ee11d234](https://github.com/Layr-Labs/tpow.fast/actions/runs/51735013565) | 1313.985 | 1416.28 | 365.50 | 0.4202 |
| [d23f38e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51735486584) | 1310.198 | 1404.12 | 365.85 | 0.7243 |
| [88468224](https://github.com/Layr-Labs/tpow.fast/actions/runs/51735931492) | 1311.004 | 1415.88 | 365.13 | 0.3096 |
| [276547ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51736445677) | 1312.766 | 1413.65 | 365.64 | 0.2248 |
| [ac404a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51736980863) | 1306.912 | 1404.12 | 365.94 | 0.6664 |
| [cb2f327a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51737539714) | 1254.488 | 1470.56 | 354.02 | 0.6785 |
| [3c2105f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51738027376) | 1246.667 | 1470.74 | 355.36 | 0.6689 |
| [5b494f67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51738525971) | 1309.477 | 1413.65 | 366.20 | 0.2751 |
| [a9a992b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51739071940) | 1310.959 | 1410.41 | 366.84 | 0.2490 |
| [b116fa0b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51739598517) | 1311.750 | 1414.05 | 366.12 | 0.5032 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [18f52a0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740699473) | 1313.105 | 1413.85 | 365.62 | 0.1667 |
| [eddb24c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51741226788) | 1312.434 | 1414.05 | 365.54 | 0.2653 |
| [a16e2919](https://github.com/Layr-Labs/tpow.fast/actions/runs/51741746191) | 1310.721 | 1412.84 | 368.85 | 0.3161 |
| [9886c649](https://github.com/Layr-Labs/tpow.fast/actions/runs/51742473359) | 1312.762 | 1413.65 | 365.33 | 0.4757 |
| [675f00bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51742975415) | 1311.749 | 1416.89 | 365.78 | 0.1154 |
| [b9fb7395](https://github.com/Layr-Labs/tpow.fast/actions/runs/51743450121) | 1311.392 | 1404.32 | 366.54 | 0.5401 |
| [004daa95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51743947504) | 1310.365 | 1416.49 | 365.77 | 0.2403 |
| [b4959a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51744469172) | 1313.164 | 1415.47 | 365.96 | 0.1618 |
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
| [4a6d3c18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745864109) | 1312.898 | 1413.85 | 365.42 | 0.2593 |
| [b946cdcf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51746675467) | 1312.474 | 1411.01 | 365.72 | 0.7119 |
| [1b54eda7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51747200083) | 1311.979 | 1410.00 | 365.89 | 0.3891 |
| [860cd238](https://github.com/Layr-Labs/tpow.fast/actions/runs/51747668399) | 1312.650 | 1410.00 | 365.74 | 0.5432 |

## Replay both buffers together

I checked the expanded code
against PR 2118 after isolating
the new page constants, tables,
X1 sector step and writer and
reader offsets. I checked the
bounds at 131072 possible base
offsets spaced 16 bytes apart.
The total allocation is 292 MiB,
including two MiB for rounding.
I tested both layouts for all
256 assignments of the page
bits, with optimization and
separately with address and
undefined behavior sanitizers.

I extracted both sets of stores,
the descriptor fields and the
transfers from the expanded
code. I wrote a different tag at
every 16-byte location. The
reads had to return the expected
tags in order, and neither
buffer could overwrite any part
of the other. I checked all
100663296 X1 vectors and
62914560 Y1 vectors per layout,
1048576 Y1 route checks and
524288 X1 deliveries. I also
checked the release of each
shared position and all 16 ranks
in each of the two X1 return
slots.

The separate replay suites
detected 45 injected errors in
the first input and 34 in the
intermediate for each layout.
These include changes to the
sector tables, orientation, row
mapping, transfer size, step,
routing and returns. These
checks cover addressing on the
host. The ranked device run
tests execution on hardware.

Relative to PR 2118 only two of
the 69 CUDA 13 device bodies
changed. The square opening
kernel kept 4248 instructions
and 166 registers. The side
worker went from 8480 to 8496
with 168 registers. Both use
zero stack and zero local
memory. I checked the matrix and
transfer counts. The version
with a wider distance between
the X1 halves had 4256 square
instructions. I chose the
smaller one. The CUDA 12 path
kept the earlier code and
matched all 68 bodies of my
compatibility control.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
