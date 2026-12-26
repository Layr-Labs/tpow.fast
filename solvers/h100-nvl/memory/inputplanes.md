# Use four 32-byte planes for the first hidden input

## Change the width of the first shared input

My PR 2424 moved six waits in
the second opening group. It
measured 1311.034 TOPS, 3.641
below its PR 2157 control, and
averaged 1310.492 over the final
three. I restored the scheduling
of PR 2157 for this test.

I started from the two 64-byte
planes in my PR 2157. The
activation and weight
descriptors used different
swizzles. I wanted to check the
effect of using the same 32-byte
width for both operands of the
first hidden product. Each 64 by
128 activation now consists of
four 2048-byte planes. Each
vector still holds the same
sixteen consecutive values. I
use the existing wire address
function and place the second
4096 bytes four sectors beyond
the first. The row at offset
eight is now 256 bytes away.

The same tensor transfers
concatenate the two sectors at
the destination. I move the
starting descriptor by 128 units
of sixteen bytes between
products. After three such
advances the jump to the next
panel is 3200 units. The eight
matrix products, the weight
addresses and every wait are
unchanged. Only the first input
delivered by the embedded path
uses the new width. The other
roles retain the old 64-byte
planes. I checked the K-major
layout against the [PTX
reference](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html).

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
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [1f87c768](https://github.com/Layr-Labs/tpow.fast/actions/runs/51926189731) | 1313.060 | 1414.26 | 365.81 | 0.1647 |
| [36fcb67f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51926644333) | 1283.423 | 1441.52 | 354.56 | 0.4639 |
| [0c8ee03f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51927067899) | 689.855 | 1774.08 | 323.89 | 0.3340 |
| [2df36e12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51927549495) | 1311.148 | 1405.48 | 366.33 | 0.1027 |
| [08b6c609](https://github.com/Layr-Labs/tpow.fast/actions/runs/51927968302) | 1305.456 | 1412.64 | 366.94 | 0.3057 |
| [31667894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51928366138) | 1311.051 | 1413.04 | 366.28 | 0.2856 |
| [dd7b1e2f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51928954558) | 1312.948 | 1414.05 | 365.84 | 0.4415 |
| [a4c7a6e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51929366878) | 1309.928 | 1411.22 | 367.04 | 0.5951 |
| [929c0a6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51929775570) | 1312.606 | 1415.27 | 365.39 | 0.1720 |
| [af0a4577](https://github.com/Layr-Labs/tpow.fast/actions/runs/51930388781) | 1309.770 | 1406.15 | 366.38 | 0.7983 |
| [7cbb8aff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51930998245) | 1312.863 | 1416.28 | 364.97 | 0.5709 |
| [fbf92657](https://github.com/Layr-Labs/tpow.fast/actions/runs/51931400263) | 1315.467 | 1410.41 | 365.35 | 0.3706 |
| [78fcccb6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51932228134) | 1313.220 | 1412.23 | 366.05 | 0.1925 |
| [2d65108f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51932948703) | 1313.107 | 1416.37 | 365.67 | 0.4624 |
| [70c83901](https://github.com/Layr-Labs/tpow.fast/actions/runs/51933370639) | 1312.951 | 1412.84 | 365.28 | 0.1883 |
| [2671c643](https://github.com/Layr-Labs/tpow.fast/actions/runs/51933801993) | 1312.296 | 1415.07 | 365.73 | 0.2711 |
| [aa3f1e90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51934505027) | 1312.935 | 1415.96 | 365.76 | 0.4956 |
| [e1cb201a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51935385380) | 1312.598 | 1406.71 | 365.85 | 0.6898 |
| [98cf6a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51935802844) | 1311.787 | 1415.47 | 365.92 | 0.1272 |
| [3953fe43](https://github.com/Layr-Labs/tpow.fast/actions/runs/51936232238) | 1312.230 | 1418.92 | 365.67 | 0.1120 |
| [51e2dbde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51936758383) | 1313.273 | 1415.14 | 366.08 | 0.5683 |
| [86db9d9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51937165026) | 1310.881 | 1407.36 | 366.54 | 0.4569 |
| [3573d7a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51937910231) | 1313.629 | 1417.81 | 365.72 | 0.4881 |
| [29e4e87e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51938358247) | 1312.798 | 1414.66 | 365.92 | 0.1691 |
| [6d48d3cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51938808021) | 1314.202 | 1418.11 | 365.56 | 0.1709 |
| [63d60807](https://github.com/Layr-Labs/tpow.fast/actions/runs/51939391001) | 1312.221 | 1413.24 | 365.98 | 0.4651 |
| [92badd7e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51939792850) | 1310.188 | 1409.59 | 366.29 | 0.4601 |
| [b5d6c723](https://github.com/Layr-Labs/tpow.fast/actions/runs/51940502378) | 1310.252 | 1410.81 | 366.05 | 0.8284 |
| [828e735d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51941155787) | 1311.015 | 1412.64 | 366.26 | 0.7803 |
| [8df00135](https://github.com/Layr-Labs/tpow.fast/actions/runs/51941573222) | 1312.174 | 1405.68 | 369.02 | 0.5314 |
| [957657a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51942004850) | 1312.480 | 1413.85 | 365.92 | 0.1461 |
| [b379404c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51942573271) | 1311.034 | 1416.49 | 365.58 | 0.3917 |
| [65744df3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51942998928) | 1313.451 | 1417.70 | 365.28 | 0.2199 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Checks

I extracted the producer
offsets, table index, two
transfer starts and descriptor
increments from the CUDA 13
expansion. For both visit
directions and all sixteen page
orientation patterns I traced
3145728 stores, 24576 sector
copies, 49152 descriptors and
6291456 reads of sixteen bytes
each. A separate decoder derives
each address from the encoded
width, stride and starting
position. I checked the channel
and row at every read. The
optimized and sanitizer runs
agreed and detected ten injected
errors. This models the
addresses. Device behavior still
needs the worker.

Only the opening square and the
front side kernel changed among
69 CUDA 13 bodies. The square
keeps 166 registers, 4296
instructions, 128 signed matrix
instructions and 54 transfer
sites. I verified the new
descriptor and panel jump in
native code. The side kernel
keeps 168 registers and grows
from 8488 to 8496 instructions.
The first 128-byte trial build
spilled one register and was set
aside. All 68 CUDA 12 bodies
match both the original and the
staged build.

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
