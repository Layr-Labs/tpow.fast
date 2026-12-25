# Split the ordinary fourth-layer multicast in the square clusters

## Split the layer four weight panel only in the square clusters

I used my four-page input of PR
2157. The square clusters in the
closing kernel have a different
schedule for their third and
fourth layers. The fourth also
has separate early copies and a
projection. I changed its
ordinary 32 KiB two-dimensional
multicast. The same issuer now
gives the same four recipients
the first 16 KiB and then the
second. Both requests complete
on the same barrier. The total
expected bytes and the order
relative to the activation load
stay fixed. The early copies,
the third layer and the other
cluster shapes keep their
instructions for loading
weights.

I took the idea for the two
adjacent requests from espitau
PR 2092. That version splits
both layers in both larger
cluster shapes. The median of
1311.813 was 2.474 lower than PR
2078. Its last three averaged
1311.905. I wanted to check
whether the split on the fourth
layer alone can let the hardware
interleave the smaller transfers
with the activation requests
without adding work to the
third. The extra issue cost can
easily outweigh a benefit.

I encoded both maps over the
same contiguous 32 MiB at
initialization and passed them
together. The second map has the
same 2048-byte rows and cuts the
tile height from sixteen to
eight. Half one adds eight to
the row and 16384 bytes to the
shared destination. The other
coordinates, mask and cache hint
are common.

My PR 2205 moved the
intermediate tables on five
pages. It measured 1312.909
TOPS, 1.766 below its PR 2157
control, and averaged 1313.645
over the final three. I left
those changes out. I returned to
my PR 2157 and changed just the
regular two-dimensional
multicast for W4 in the square
cluster.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e2787a63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719067694) | 1311.813 | 1414.26 | 365.54 | 0.2048 |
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
| [1850e2b7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51776394204) | 1312.130 | 1411.42 | 365.84 | 0.3518 |
| [c73d54b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51776892634) | 1302.499 | 1416.08 | 367.49 | 0.5397 |
| [c06b4425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51777359557) | 1313.028 | 1414.46 | 365.68 | 0.2060 |
| [d5cdc3fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51777812168) | 1308.096 | 1410.61 | 366.97 | 0.3735 |
| [c0f0a201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51778295598) | 1312.909 | 1415.88 | 365.36 | 0.2708 |

## Check the shape, sender, mask and destination

I checked all 78359 expanded
lines against PR 2157 after
normalizing source locations and
applying only the intended map
and issue changes. I compiled
two more variants for the third
layer and for both layers in
square clusters. I deleted and
doubled each of 68 selected
lines. All 136 changes were
detected for each variant.

I extracted the map shape,
routing functions, mask table,
sender guards, block formula and
split offsets into C++. I fixed
a line lookup in this test to
match the instruction operand
itself. For both stages I swept
the full 32 by 16 panel and
column domain in each layer. I
compared all 33554432 eight-byte
words delivered to the four
recipients with the original
linear addresses and shared
destinations. I checked the
masks against the column groups
and verified 32768 bytes per
recipient panel. I ran optimized
and sanitizer builds for all
three variants. This does not
model the timing of the
barriers.

The CUDA 13 square kernel went
from 4592 to 4632 static
instructions including eight
extra two-dimensional multicast
instructions. Changing the third
layer gave 4640 and changing
both gave 4688. All three kept
168 registers. There was no
spill or stack use there. The
two smaller kernels changed
eleven and seventeen parameter
offsets by 128 bytes and kept
the same instruction counts. The
remaining 66 bodies were
bit-identical. Both host vector
tests passed and the CUDA 12
build matched the 68 bodies of
my compatibility control.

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
