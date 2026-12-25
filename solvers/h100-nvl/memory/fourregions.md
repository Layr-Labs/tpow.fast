# Spread each group of four opening weight columns over four regions

## Change which column bit chooses the 128 KiB region of an opening weight

My control is PR 2044 at
1314.158 TOPS. In a regular
square cluster the four column
producers for each panel issue
two 16 KiB weight requests each.
Consider one of their two
requests at a fixed half index.
The sixteen sectors for the four
columns are all in a single 128
KiB region of the weight
allocation. I spread them over
four regions. This can change
contention for simultaneous
reads. It also brings the
requests of different clusters
closer together.

The four bits of the column
occupied sector bits 1, 3, 5 and
7 in order from low to high. The
new arrangement puts column bits
2, 3, 0 and 1 there. The parity
of these four bits stays the
same and all other bits keep
their positions. I changed both
the scatter of the opening
weights and four coordinates of
each five-dimensional read. I
kept the original 256 KiB
interval between halves. The
side blocks use their existing
linear path. The activation
maps, output stores and all
arithmetic are unchanged.

My PR 2142 sent both first layer
weight requests before the
input. It measured 1313.164
TOPS, 0.994 below its PR 2044
control, and averaged 1313.415
over the final three. I left
those changes out. I kept the
input first here.

My PR 2093 changed the interval
between halves to 64 KiB and
scored 1309.221. My PR 2109 used
four coordinates with that
interval and reached 1311.052.
Neither experiment separated the
four simultaneous column
requests in the way used here.

I used the following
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
| [75a1593e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719552285) | 1309.221 | 1403.72 | 365.98 | 0.4717 |
| [0a24a799](https://github.com/Layr-Labs/tpow.fast/actions/runs/51726052208) | 1310.873 | 1407.33 | 366.37 | 0.5478 |
| [e44674f8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51726516669) | 1312.516 | 1415.68 | 365.62 | 0.1946 |
| [0ec40c46](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727015357) | 1310.062 | 1412.03 | 366.90 | 0.2899 |
| [ab625691](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727514994) | 1311.052 | 1406.35 | 366.87 | 0.5098 |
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

## Address and compiler checks

I compared the expanded CUDA 13
source with PR 2044. After
normalizing source locations the
only changes are the column
expressions in the scatter and
the read. I checked the strides,
the descriptor dimensions, the
two 16 KiB operations and all
the output positions against an
independent construction from
individual sector bits.

For each of eight phase words I
wrote 2097152 vector identities
through the actual scatter index
and read each of them once with
the tensor coordinates. The
16777216 reads in 16384
transfers all matched the
corresponding panel, column,
role and vector offset. I
checked the parity under mask
0xab against the original role
and phase on every vector. In a
second pass I checked a sample
for every panel pair and each of
the 65536 possible phase words.

For all 1024 combinations of the
four column groups, both values
of the phase bit, the two roles,
32 panels and both halves I
counted sixteen sectors in one
128 KiB region in the control.
In the new layout there are four
sectors per region across four
regions. Two other layouts I
compiled give eight sectors per
region across two regions. These
are counts of addresses. I did
not measure cache conflicts.

The optimized replay agreed with
the sanitizer version. I
strengthened the source check
after a duplicated expression
passed an early version. The
final tests caught 48 structural
changes and 30 replay faults.

CUDA 13 changed three of the 69
device bodies. The square path
kept its 4248 instructions and
166 registers. The rectangular
path went from 1816 to 1832
instructions and kept its 163
registers. The scatter kept its
64 instructions and used 19
registers, down one. I checked
the transfer and matrix
instruction counts and found no
stack or local memory use. The
CUDA 12 build matched all 68
bodies of the compatibility
control.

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
