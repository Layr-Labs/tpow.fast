# Use two long rows for each third layer input sector

## Use two 2048-byte rows for each third-layer input sector

I kept the long opening rows and
original weight descriptors of
my PR 2044 at 1314.158 TOPS. I
changed the descriptor for the
activations going from layer two
to layer three. I want to test
the cost of the shape of the
transfer at the same global and
shared addresses. This isolates
an independent change in zereraz
PR 2054 which combined it with
long rows for the opening
weights and reached 1313.365. My
PR 2048 tested longer rows for
the flat fourth-layer activation
descriptor on the earlier PR
2018 and measured 1311.797. I
kept that flat descriptor in its
original form here.

Each request spans three or six
sectors of 4096 bytes each. The
sectors begin at the same offset
in consecutive units of sixteen
2 MiB pages. I made the first
dimension 256 unsigned
eight-byte elements and the
second two rows per sector. I
divide the incoming line number
by sixteen at issue. The
producer uses whole sectors and
all the starts are divisible by
4096 bytes. No change to a
writer, routing table or
synchronization count is needed.

My PR 2145 computed the
third-layer input line relative
to the first step. It measured
1312.474 TOPS, 1.684 below its
PR 2044 control, and averaged
1310.666 over the final three. I
left those changes out. Here I
use the original line expression
of PR 2044.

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
| [db9a0bdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693918613) | 1311.797 | 1408.99 | 366.00 | 0.5800 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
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
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
| [4a6d3c18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745864109) | 1312.898 | 1413.85 | 365.42 | 0.2593 |
| [b946cdcf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51746675467) | 1312.474 | 1411.01 | 365.72 | 0.7119 |

## Check the shape, all source intervals and the generated code

I took the new and control
descriptors, strides, sizes and
line calculation from the
expanded CUDA 13 source. I
replayed both possible page bits
for each of the 10296 visits
over all four row groups and all
32 panels. I checked each
six-sector request and the two
three-sector halves. I checked
each start against the earlier
128-byte units and verified the
complete region was inside the
allocation. The flat map also
passed a regression test with
1280 starts for each version.

Across the two versions that was
15817216 requests. The sanitizer
build checked every request and
sampled 9584640 vector offsets.
A second optimized build checked
all 16196173824 offsets of
16-byte vectors. I tested
changes to the element width,
extents, strides, tile
dimensions, step sizes and line
conversion. The checker rejected
all thirteen faults. This
compares address calculations on
the host. The ranked device run
tests the descriptors on
hardware.

I compared the compiled device
functions. Sixty-six matched
exactly under CUDA 13. The
square, side and rectangular
closing kernels gained eight,
sixteen and sixteen instructions
respectively. The changes in
opcode counts were extra uniform
shifts and a different number of
padding instructions. All three
kept their previous register
count, zero stack and zero local
memory. I checked the counts of
matrix operations, transfers and
branches. The CUDA 12 build kept
the original map and matched all
68 bodies of my compatibility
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
