# Separate the four input groups on each page

## Separate the four groups reading the input at the same time

I used my PR 2157 worker with
four input pages, a five-page
intermediate ring and a one-page
head. I changed the order of the
sixteen bases in one host array.
The earlier order placed the
four simultaneous groups on one
page, using four of its sixteen
128 KiB regions. Each group uses
48 KiB across two panels. The
two nearest sectors belonging to
different groups were just 4 KiB
apart.

I tested every combination of
four of those sixteen bases. I
measured the shortest circular
distance within a page, between
any two sectors used by
different groups, under both
page orientations. The largest
possible minimum was eleven
sectors. Only four of the 1820
sets attained it. They were
disjoint and covered every base,
so there is only one optimal
partition for this measure. I
transposed the four by four
table to realize that partition.
Every group still shares its
page with the other three. All
sixteen 128 KiB regions are now
in use per step.

This puts more distance between
the accesses of the four groups.
It could also reduce locality
and increases the number of
regions used at once. The
spacing calculation alone cannot
establish an effect on device
bandwidth or the benchmark. The
number of bytes, requests,
participating cores and page
orientations stays fixed.

My PR 2200 spread the twelve
regular columns of layer three.
It measured 1312.206 TOPS, 2.220
below its PR 2143 control, and
averaged 1312.274 over the final
three. I left those changes out.
I returned to the worker in my
PR 2157 and changed just the
order of the input bases.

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
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [e6fb69bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51756624010) | 1312.337 | 1413.85 | 365.68 | 0.2031 |
| [aa110fcb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51758772618) | 1314.180 | 1419.53 | 364.66 | 0.5023 |
| [696114b3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51759253384) | 1312.457 | 1416.08 | 366.14 | 0.2118 |
| [850453e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51759704241) | 1312.605 | 1411.42 | 365.46 | 0.2279 |
| [582b1836](https://github.com/Layr-Labs/tpow.fast/actions/runs/51760229839) | 1237.523 | 1480.98 | 352.58 | 0.2868 |
| [be1eb02b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51760812718) | 1312.702 | 1414.86 | 365.63 | 0.2432 |
| [9af22c99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51761310703) | 972.473 | 1644.45 | 335.05 | 0.3584 |
| [f6c8d690](https://github.com/Layr-Labs/tpow.fast/actions/runs/51761830579) | 1313.290 | 1412.23 | 365.54 | 0.1741 |
| [0f6ef082](https://github.com/Layr-Labs/tpow.fast/actions/runs/51762347666) | 1312.905 | 1408.97 | 365.73 | 0.3994 |
| [ba5d959f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51762857039) | 1310.476 | 1405.34 | 366.19 | 0.4077 |
| [540a0f85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51763358653) | 1312.922 | 1418.11 | 368.57 | 0.1503 |
| [dcbb1006](https://github.com/Layr-Labs/tpow.fast/actions/runs/51763844835) | 1313.125 | 1418.31 | 365.43 | 0.1695 |
| [dacdf3c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51764343603) | 1312.298 | 1414.05 | 364.99 | 0.2501 |
| [26e70fe5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51764820024) | 1267.992 | 1462.88 | 353.45 | 0.2494 |
| [7593d0a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51765479135) | 1313.113 | 1415.47 | 365.56 | 0.4501 |
| [816fb275](https://github.com/Layr-Labs/tpow.fast/actions/runs/51765989688) | 1308.498 | 1414.86 | 366.13 | 0.4589 |
| [9f75eced](https://github.com/Layr-Labs/tpow.fast/actions/runs/51766453181) | 1313.120 | 1417.91 | 365.29 | 0.2329 |
| [f15e7b9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51766899137) | 1313.614 | 1412.84 | 365.63 | 0.1563 |
| [656743d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51767394592) | 1281.115 | 1437.56 | 354.71 | 0.4304 |
| [ff589d8c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51767896901) | 1313.065 | 1414.86 | 365.20 | 0.2878 |
| [c6e7f9db](https://github.com/Layr-Labs/tpow.fast/actions/runs/51768406486) | 1312.135 | 1412.64 | 365.79 | 0.4387 |
| [8692a7cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51768898111) | 1311.784 | 1408.99 | 365.97 | 0.6674 |
| [90609916](https://github.com/Layr-Labs/tpow.fast/actions/runs/51769387159) | 1276.586 | 1449.30 | 352.85 | 0.5393 |
| [354d4f30](https://github.com/Layr-Labs/tpow.fast/actions/runs/51769879932) | 1313.514 | 1417.50 | 365.43 | 0.1154 |
| [ee21c969](https://github.com/Layr-Labs/tpow.fast/actions/runs/51770369829) | 1312.869 | 1415.55 | 365.47 | 0.2651 |
| [fb2bfa7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51770844212) | 1296.897 | 1418.11 | 368.88 | 0.2865 |
| [33aa336d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51771332847) | 1309.586 | 1419.93 | 365.70 | 0.2088 |
| [41a87519](https://github.com/Layr-Labs/tpow.fast/actions/runs/51771823114) | 1313.060 | 1414.86 | 365.18 | 0.1772 |
| [e0d48ce2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51772305617) | 1313.417 | 1414.05 | 365.53 | 0.2592 |
| [626c8efd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51772779076) | 1311.004 | 1412.03 | 366.01 | 0.3042 |
| [41377e13](https://github.com/Layr-Labs/tpow.fast/actions/runs/51773234401) | 1288.235 | 1444.18 | 353.64 | 0.3545 |
| [bcf7a111](https://github.com/Layr-Labs/tpow.fast/actions/runs/51773710504) | 1311.424 | 1413.85 | 365.90 | 0.3011 |
| [aad57c61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51774157039) | 1312.448 | 1413.24 | 366.08 | 0.2343 |
| [344feece](https://github.com/Layr-Labs/tpow.fast/actions/runs/51774656194) | 1310.069 | 1406.55 | 367.64 | 0.5415 |
| [13a7d815](https://github.com/Layr-Labs/tpow.fast/actions/runs/51775414033) | 1311.616 | 1418.31 | 365.63 | 0.4193 |
| [077ef2bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51775914112) | 1312.206 | 1414.46 | 365.20 | 0.2645 |

## Check the active table and all the requests

My Python search compared
sectors pairwise. An independent
C++ test scanned consecutive
occupied sectors in a circular
array and reproduced the full
distance histogram for 1820
sets. I included both
orientations of the page. I
checked the expanded CUDA 13
source against PR 2157. The only
change among 78346 lines after
normalizing line references was
the table itself. I verified the
only active call site, the
argument order and the
destination. All 69 CUDA 13
device bodies were byte
identical to PR 2157.

I tested two other ways of
assigning the bases to pages.
Both spread the four groups over
four different pages. I chose
the single-page grouping to
isolate the change in offsets.
My optimized and sanitized C++
tests used the actual host
assignment and the addresses
used by the writer and reader. I
replayed 8192 requests to 32768
recipients and checked 6291456
input vectors for each variant,
including all sixteen choices of
page bits. After updating the
fault injector to recognize the
changed array literals I
detected all fifty deliberate
faults per variant.

I checked 768 input sectors,
1056 intermediate sectors and
192 head sectors for all 1024
orientations of the ten active
pages. I also checked 131072
possibilities for the relative
alignment. All three builds kept
the same CUDA 13 device code.
The CUDA 12 build of the
submitted version matched the 68
device bodies of my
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
