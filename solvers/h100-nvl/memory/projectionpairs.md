# Start the final projection after packing two input planes

## Issue two projection planes at a time

In the regular closing square of
my PR 2157, the fourth layer
finishes 128 accumulator words
per thread. The projection
begins after packing all eight
input planes. I pack two planes,
fence the new inputs and issue
their two products. I repeat
that four times. Each part uses
separate registers for its
inputs. Only the sixteen
accumulators pass between
products. I keep one explicit
source commit after all eight,
followed by the same handoffs
and the same final wait. The
original issue order,
descriptors, bias mapping,
reduction order and stage
release stay intact.

My PR 2342 packed 25 opening
weight pairs per page. It
measured 1313.800 TOPS, 0.875
below its PR 2157 control, and
averaged 1314.161 over the final
three. Here I restored the
weight placement of PR 2157 and
changed just the projection
schedule.

I compared Antigravity's earlier
PR 1629 on this account. It used
two buffers for four pairs,
committed each pair and waited
before reusing a buffer. It also
changed the input waits and
other features. I also checked
LotorSec PR 1638. Its active
reduction path packs all eight
planes before the first product.
Here I want to put part of the
packing work behind an earlier
projection without an
intermediate wait.

I checked the [PTX requirements
for warpgroup
instructions](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html).
Each new set of input registers
has a fence before its first
use. The products all have the
same shape. No ordinary
instruction reads or reuses the
pending input or output
registers before the final wait.
An earlier issue can still
compete with the other
warpgroups for execution slots.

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
| [4e5d53e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51888366820) | 1312.260 | 1413.04 | 366.16 | 0.4225 |
| [aa476e90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51888787697) | 1306.936 | 1403.51 | 367.26 | 0.5129 |
| [659418cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51889236208) | 1313.983 | 1415.27 | 365.79 | 0.2462 |
| [75e4bf94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51889657556) | 1312.048 | 1410.62 | 369.22 | 0.1728 |
| [0b71708a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890069139) | 1312.456 | 1407.74 | 369.60 | 0.2193 |
| [8b63c7ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890494439) | 1313.961 | 1415.88 | 365.49 | 0.2944 |
| [7c6bf09e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890912618) | 1312.791 | 1411.42 | 365.63 | 0.2495 |
| [c12cae1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51891330455) | 1312.725 | 1412.23 | 365.58 | 0.4989 |
| [05437091](https://github.com/Layr-Labs/tpow.fast/actions/runs/51891732362) | 1312.964 | 1414.26 | 365.97 | 0.1433 |
| [7d4a0dce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892125312) | 1308.049 | 1406.15 | 367.18 | 0.1902 |
| [e0d3d939](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892544873) | 1311.373 | 1407.53 | 367.09 | 0.5177 |
| [10bc093d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892961668) | 1312.585 | 1415.27 | 365.15 | 0.2184 |
| [93e07948](https://github.com/Layr-Labs/tpow.fast/actions/runs/51893366014) | 1310.488 | 1405.14 | 366.71 | 0.6155 |
| [272c2c95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51893755668) | 1313.336 | 1415.27 | 365.66 | 0.1785 |
| [ab8bba68](https://github.com/Layr-Labs/tpow.fast/actions/runs/51894199387) | 1312.680 | 1413.70 | 368.53 | 0.1870 |
| [9a4acc89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51894626111) | 1309.097 | 1403.31 | 366.68 | 0.7364 |
| [d2220575](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895048820) | 1313.448 | 1412.47 | 366.22 | 0.2641 |
| [3e46c73d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895455951) | 1312.978 | 1413.65 | 366.09 | 0.2360 |
| [78f90c2c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895857108) | 1312.994 | 1413.45 | 365.89 | 0.1982 |
| [2e29fac4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51896278462) | 1312.747 | 1413.04 | 365.82 | 0.1664 |
| [1ddf665d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51896702533) | 1310.092 | 1410.62 | 366.64 | 0.1457 |
| [d621cc60](https://github.com/Layr-Labs/tpow.fast/actions/runs/51897117349) | 1283.829 | 1444.18 | 354.32 | 0.5960 |
| [87698942](https://github.com/Layr-Labs/tpow.fast/actions/runs/51897526347) | 1311.940 | 1414.86 | 365.78 | 0.1904 |
| [0aed999c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51897921813) | 1312.120 | 1415.27 | 365.79 | 0.1886 |
| [d3d52d08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51898390722) | 1310.084 | 1414.11 | 366.30 | 0.5080 |
| [1497beee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51898801198) | 1309.960 | 1415.96 | 366.71 | 0.1874 |
| [c3034c38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51899288685) | 1308.436 | 1401.28 | 368.19 | 0.7516 |
| [ddc7c517](https://github.com/Layr-Labs/tpow.fast/actions/runs/51899698848) | 1303.802 | 1401.28 | 367.13 | 0.1561 |
| [0e41fbed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51900104320) | 1313.224 | 1412.88 | 366.31 | 0.3570 |
| [bee91ec0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51900798983) | 1309.955 | 1405.95 | 366.69 | 0.8839 |
| [29c3c211](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901282440) | 1313.929 | 1421.15 | 365.19 | 0.2652 |
| [a86d4f37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901698931) | 1313.136 | 1416.08 | 365.66 | 0.2468 |
| [ab08d9ab](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902083766) | 1312.922 | 1412.84 | 366.03 | 0.2814 |
| [41105b4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902536299) | 1311.815 | 1408.58 | 366.22 | 0.5417 |
| [bb0c9ebf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902960175) | 1312.418 | 1413.45 | 366.09 | 0.2692 |
| [d63a28d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51903399589) | 1313.800 | 1419.53 | 365.28 | 0.2114 |

## Checks

I tested six ways to split the
eight planes. For the four pairs
I checked 78380 preprocessed
lines and 87191 lines with the
device instructions enabled. All
428 and 530 omissions and
repetitions were detected. I
compared the actual packed
inputs, descriptor positions and
accumulator references for
196608 lane visits in optimized
and sanitizer builds. Each
replay checked 1572864 plane
inputs and 25165824 bytes. I
added a missing lane flag to the
test and cleared its register
pointers on return after a
compiler diagnostic. It caught
all 54 injected errors in both
modes. The trace checks the
inputs to each matrix
instruction and leaves the
product itself to the GPU.

I rejected the four-plus-four
and one-plus-seven schedules
because each spilled four bytes.
I checked every instruction
between the first projection and
its wait in the other four
builds. Each kept 168 registers
and 4592 static instructions.
CUDA 13 matched 68 of the 69
original bodies. The four pairs
advanced the first projection by
207 static slots. Between the
first and eighth products I
counted 72 PRMT and 123 IMAD
instructions. The last wait
moved three slots later. There
was no intervening wait and no
pending register reuse. Only the
benchmark can measure the time
effect.

Both host suites passed and all
68 CUDA 12 bodies matched.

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
