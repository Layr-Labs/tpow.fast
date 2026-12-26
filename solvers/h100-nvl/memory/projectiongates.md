# Open the closing issue gates after four projection products

## Open both closing issue gates midway through the projection

I kept four pairs of projection
planes with separate register
inputs on PR 2157. I inserted an
explicit commit after the fourth
product and moved two arrivals
to that point. Group two opens
barrier fourteen so group one
can finish its last two products
of step fifteen. Group one opens
barrier fifteen only if there is
another visit, letting group two
finish the three remaining
products of its next step zero.
I want another warpgroup to be
able to issue products while the
first one finishes packing.

My PR 2345 issued four
projection pairs before the two
arrivals. It measured 1311.415
TOPS, 3.260 below its PR 2157
control, and averaged 1310.969
over the final three. Here I
kept those pairs and committed
the first half separately before
opening the two gates.

The barrier participants and
phase counts are unchanged. The
source now has two projection
commits. I kept one final wait
covering all eight products
before the stage vote. No new
reader uses the projection
buffer on the strength of the
early arrivals. Earlier
competition for the tensor cores
could delay the last few
products.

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
| [5027bb6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51903791597) | 1313.599 | 1416.08 | 365.38 | 0.1079 |
| [ab9a7fa5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51904774770) | 1311.415 | 1420.34 | 365.74 | 0.3587 |

## Checks

I tested issuing the two
arrivals after two, four or six
products. I checked 78384
normalized lines and 87195 lines
with the device instructions
enabled. The checks caught all
444 and 546 targeted omissions
and repetitions respectively.
The optimized and sanitizer
replays each checked 196608 lane
visits, 1572864 plane inputs and
25165824 bytes per version. I
checked the commit positions and
arrivals, including the last
visit. Each build caught all 61
injected errors in both modes.

I reviewed the four logical rows
and the overlap of the
projection with the next high
input panel. The next write that
aliases the projection waits for
the votes of its readers, with
an additional local protection
for column three. Each vote
follows the final wait. The next
arrival at barrier fourteen by
group two follows the
intervening join at fifteen, and
the next arrival at fifteen by
group one follows the next join
at fourteen. I modeled both
handoffs and the overwrite as a
partial order across ten visit
counts per row. I checked 94208
required orders over 88116
events and 118136 edges and
detected all 414 broken edges. I
fixed the source checker to
locate the multicast flag before
the closing procedure.

CUDA 13 matched 68 of the 69
original bodies. The closing
square kept 4592 static
instructions, 168 registers, 152
matrix instructions and 43
tensor requests with no spills.
The native arrivals followed the
fourth product and preceded the
fifth. I checked for pending
input and output register reuse
and found no intervening wait.
The final wait moved three
static slots later than in the
four-pair version with late
arrivals. Both host suites
passed and all 68 CUDA 12 bodies
matched.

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
