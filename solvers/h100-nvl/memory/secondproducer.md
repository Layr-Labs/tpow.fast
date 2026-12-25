# Use warp four for the seven-return issue in layer four

## Move the seven-return producer to warp four

The closing worker of my PR 2044
scored 1314.158 TOPS and
averaged 1314.481 over the last
three trials. Warp zero submits
the next input slice and
sometimes a weight slice too.
All three groups need the
result. I wanted to take the
longer transfer sequence out of
the first group's path to its
matrix operations. I kept the
original order of issue, wait
and compute in the middle steps
but changed which warp does the
work.

In the square closing worker the
producer that sends weights gets
seven returns for that buffer,
including the local block. The
input-only producer gets three
remote returns and relies on
local completion in the first
group. I kept the three-return
case on warp zero. For steps two
through twelve, when the next
issue sends both input and
weight, I used the elected lane
in warp four instead. Each
transfer keeps the same target,
operation, multicast mask,
stage, empty wait and parity. I
kept the prologue, final steps,
supplemental workers and CUDA 12
code path.

My PR 2129 moved eleven closing
waits after commit. It measured
1254.488 TOPS, 59.670 below its
PR 2044 control, and averaged
1253.759 over the final three. I
left those changes out. I kept
the original five bias pairs in
registers and the wait before
commit.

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
| [d7fbd656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720037417) | 1306.340 | 1418.92 | 366.84 | 0.1570 |
| [7458951d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720518895) | 1311.211 | 1411.22 | 366.42 | 0.5299 |
| [63ecb3cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720965045) | 1312.575 | 1414.05 | 365.64 | 0.2468 |
| [8fff02d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721451917) | 1313.186 | 1412.43 | 365.51 | 0.4125 |
| [2218f1f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721970842) | 1310.749 | 1404.12 | 367.05 | 0.5376 |
| [4e01511d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51722552710) | 1305.749 | 1404.12 | 366.79 | 0.5053 |
| [12acdb6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723042223) | 1307.365 | 1402.30 | 367.34 | 0.4640 |
| [2a07ba5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723532532) | 1312.269 | 1415.68 | 365.53 | 0.1866 |
| [57de0d6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724039795) | 1308.929 | 1402.91 | 365.95 | 0.5893 |
| [a66dfee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724522255) | 1292.124 | 1444.75 | 353.77 | 0.7604 |
| [c569d1ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51725101149) | 1081.419 | 1603.68 | 351.95 | 0.4606 |
| [83e091d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51725591481) | 1281.107 | 1448.35 | 354.74 | 0.4509 |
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

## Producer and order checks

I compared eleven expanded stage
bodies against PR 2044. I
checked the actual conditions on
the phase, shape, version,
buffer count and return route. I
also checked the body of the
transfer function for any
remaining dependency on the
caller's warp, thread or elected
lane. I replayed 160 return
routes and verified the expected
destination sets, including the
local vote. I ran seven visits
including the first, the last
and wrap boundaries, all sixteen
ranks, eleven stages and all 32
choices for the elected lane in
each warp. Across 15138816
thread decisions the replay
found exactly one issue and one
wait in each of 39424 cases.
Warp four handled 19712. I
checked a second version that
moves only the seven-return
issues for even buffers. It
moved 8960. Optimized and
sanitizer runs agreed. I changed
44 places in the expanded code
and tested 21 changes to the
replay. The checks detected each
fault.

I modeled the order of the
middle stages with 1104 nodes,
3816 common dependencies and 176
producer edges. The graph
includes local completion before
reuse, all row and column
deliveries and the later release
of the even slots in the third
group. I checked four choices
for the eligible issues, namely
all, odd, even and none. All
four graphs were acyclic. That
model treats the boundary
transfers and returns as inputs.
It does not measure overlap on
the device.

In my CUDA 13 build 68 of 69
device bodies matched PR 2044
exactly. The square closing
kernel kept 4592 static
instructions, 168 registers and
no stack or local memory. I
checked 144 large matrix
instructions, eight narrow ones
and 43 multicast sites. The
version that moves only the even
buffers had 4584 instructions.
All 68 bodies in the CUDA 12
build matched the compatibility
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
