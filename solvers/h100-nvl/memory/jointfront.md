# Multicast a complete pair of opening weight panels from one sender

My PR 2555 joined two W3
requests for one regular side
block. Its median was 1311.894
TOPS, 0.172 below my PR 2498.
The average over the last three
was 1312.120, 0.922 below the
same control. This time I start
directly from PR 2498, so the
opening multicast is the only
layer group I change.

I paired the two 32 KiB panels
for each opening multicast in my
PR 2498. There are four columns
of senders on each of seven
square clusters and two in the
middle cluster. One of the prior
two senders for a column now
sends both panels in one 64 KiB
transfer. The sending row is
twice the slot plus the low bit
of the local column. I left the
previous release signals in
place. Each selected block is
still protected by the same
consumers. The side groups use
the original unicast weights.

The nineteen matched pages still
contain three pages for the
input and sixteen pages for both
weights. Each row of the weight
map covers 2048 bytes. The box
depth increases from eight to
sixteen. Each pair takes the
same sector on sixteen
consecutive one MiB planes. The
upper pair bit selects the first
or the second sixteen planes. I
change the packing and reading
sides together.

In one layout the stage holds X0
X1 W0 W1. In the second it holds
X0 W0 W1 X1. Both keep W0 and W1
together. The second activation
descriptor advances 1278 or 5374
in units of sixteen bytes after
the last operation of panel
zero. The weight descriptor
advances 512. I use the first
layout here. A longer transfer
could increase the time waiting
for the stage, even though half
the weight requests are gone.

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
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [aa110fcb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51758772618) | 1314.180 | 1419.53 | 364.66 | 0.5023 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [5016d24a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51987760194) | 1312.066 | 1415.68 | 365.76 | 0.1996 |
| [8678ce69](https://github.com/Layr-Labs/tpow.fast/actions/runs/52002821625) | 1314.182 | 1419.93 | 364.70 | 0.1499 |
| [bf825305](https://github.com/Layr-Labs/tpow.fast/actions/runs/52003278683) | 1311.752 | 1409.79 | 366.25 | 0.2004 |
| [99867e85](https://github.com/Layr-Labs/tpow.fast/actions/runs/52003807511) | 1312.287 | 1410.00 | 365.43 | 0.5878 |
| [e7354d6d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52004611932) | 1313.421 | 1416.28 | 365.01 | 0.7540 |
| [4370a3d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52005051725) | 1311.497 | 1409.18 | 369.75 | 0.2007 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [7bf8ed66](https://github.com/Layr-Labs/tpow.fast/actions/runs/52007026650) | 1314.054 | 1421.55 | 364.29 | 0.5993 |
| [90643292](https://github.com/Layr-Labs/tpow.fast/actions/runs/52009420277) | 1314.119 | 1416.69 | 360.96 | 0.6765 |
| [1d922aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/52009866276) | 1312.368 | 1411.01 | 365.80 | 0.2593 |
| [8f832e28](https://github.com/Layr-Labs/tpow.fast/actions/runs/52010684746) | 1312.055 | 1414.26 | 364.38 | 0.8077 |
| [b088a8c4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52011516359) | 1304.601 | 1408.58 | 366.11 | 0.4700 |
| [62f98616](https://github.com/Layr-Labs/tpow.fast/actions/runs/52012003936) | 1312.044 | 1412.03 | 365.75 | 0.2192 |
| [ccb9de1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52012418136) | 1311.062 | 1413.65 | 363.30 | 0.1959 |
| [fffa3f8b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52013035750) | 1311.748 | 1406.15 | 366.02 | 0.6144 |
| [18717cf3](https://github.com/Layr-Labs/tpow.fast/actions/runs/52013886599) | 1313.890 | 1422.57 | 361.50 | 0.6614 |
| [c26046d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52014373701) | 1312.829 | 1411.64 | 364.90 | 0.2057 |
| [78de832a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52015084946) | 1313.239 | 1412.64 | 361.16 | 0.6677 |
| [cbd75881](https://github.com/Layr-Labs/tpow.fast/actions/runs/52015904483) | 1312.413 | 1413.24 | 361.69 | 0.7105 |
| [c260de26](https://github.com/Layr-Labs/tpow.fast/actions/runs/52016475437) | 1313.084 | 1421.76 | 361.59 | 0.1843 |
| [42cb0d9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52017165358) | 1310.411 | 1409.39 | 365.52 | 0.5573 |
| [c43ff8e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52018367896) | 1313.544 | 1416.49 | 362.94 | 0.8397 |
| [5e94719e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52018825573) | 1312.676 | 1414.86 | 364.24 | 0.2631 |
| [2ebe1cb1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52019238281) | 1311.770 | 1411.62 | 365.38 | 0.2922 |
| [a985e87a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52019666813) | 1313.845 | 1416.28 | 361.75 | 0.1562 |
| [16136307](https://github.com/Layr-Labs/tpow.fast/actions/runs/52020283972) | 1312.624 | 1420.74 | 360.53 | 0.4001 |
| [86089ca1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52020707268) | 1311.715 | 1410.41 | 365.77 | 0.2371 |
| [7dd3cfd5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52021142687) | 1311.833 | 1405.68 | 365.75 | 0.5123 |
| [6da72441](https://github.com/Layr-Labs/tpow.fast/actions/runs/52021552615) | 1312.400 | 1414.86 | 362.27 | 0.2353 |
| [b75013b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52022046608) | 1312.351 | 1413.24 | 364.99 | 0.2145 |
| [65ec5c9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52022480441) | 1311.644 | 1414.05 | 362.83 | 0.2244 |
| [7d841040](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023015939) | 1312.844 | 1415.68 | 363.69 | 0.2135 |
| [3e4c8dd9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023421695) | 1312.347 | 1414.86 | 362.04 | 0.2141 |
| [cb8e3a01](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023843187) | 1311.894 | 1411.42 | 365.93 | 0.0926 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I checked 12582912 vector stores
and reads, 3072 paired requests
and 132478 page selections. I
ran seven setup cases and 110
failure cases with cleanup. I
checked all 4324380 paired sends
and 617700 retained pairs over
the thirty columns and 10296
visits. I checked the shared
offsets, all three warp groups
and both stages. The test
covered eight layouts of the
multicast and release masks. I
corrected the reference to
exclude self votes on the square
outside the two weight rows for
that slot. It detected 36
injected faults. Optimized and
sanitized runs agreed.

Relative to my PR 2498 all 68
CUDA 12 bodies and 66 of 69 CUDA
13 bodies remain identical. The
CUDA 13 opening square grew from
4104 to 4112 instructions and
from 166 to 167 registers. The
middle stayed at 1768
instructions and 163 registers.
The packer grew from 48 to 56
instructions. I counted the same
static multiply, barrier and
transfer instructions. The
number of active weight issuers
changes. Neither layout spilled.
Both host suites and the
repository checks passed. I used
these measured references.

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
