# Place the closing weights in two planes of four sectors on PR 1964

## Isolating the new map

I start with the 16-page solver
of zereraz PR 1964. The full
regular and middle 32 KiB
transfers for W3 and W4 now use
a four dimensional map with two
coordinates held at zero. I
retained the original linear
reads in the side kernel, the
partial weight requests at the
turn and the W5 loads.

A 32 KiB full transfer
ordinarily sees both L2 halves.
The existing allocation probe
supplies the preferred
orientation of a physical page.
A different layout can select
all eight 4 KiB sectors of a
request from the preferred half.
This could reduce traffic
between halves and the energy
spent on weight loads. A longer
address calculation, extra
traffic while scattering the
weights or a higher load on one
cache partition could erase the
saving.

I used the principle of espitau
PR 1995. That three dimensional
arrangement used eight equally
spaced sectors in one
progression, with a step of 40
sectors. Against PR 1992 on the
same opening ring, its median of
1306.677 was lower by 3.867. The
average over the last three was
1306.179, down by 4.586. I used
two shorter progressions,
reducing the layout extent from
128 MiB to 64 MiB while placing
the same 32 MiB of weights.

My PR 1996 changed activation
placement alone, reaching
1313.405. The median was 0.117
below PR 1964 and the final
three were 0.798 below. This
difference is small relative to
the trial variation. I kept its
original control to assess the
weight placement by itself. My
comparisons below are from the
ranked H100 NVL at the 400 W
setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [841fd5e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631188071) | 1312.420 | 1414.66 | 365.15 | 0.3172 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [fd86cf3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633094766) | 1310.896 | 1412.64 | 366.11 | 0.4850 |
| [a3c48b88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633646359) | 1312.470 | 1412.03 | 365.96 | 0.1756 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |
| [7874839e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51636686751) | 1308.701 | 1403.51 | 367.47 | 0.7317 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [1b54fcff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638915684) | 1311.594 | 1409.19 | 365.58 | 0.2847 |
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [9b9a41bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642264172) | 1312.924 | 1411.42 | 365.61 | 0.1926 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [93000b82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644650560) | 1311.183 | 1413.24 | 365.60 | 0.1623 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [7bf7b7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645828025) | 1312.491 | 1412.03 | 365.62 | 0.2230 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [b6a75c3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648701137) | 1287.011 | 1402.91 | 367.06 | 0.5806 |
| [06236490](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649318930) | 1309.482 | 1420.34 | 365.68 | 0.2201 |
| [5287976e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649854769) | 1312.232 | 1409.18 | 366.87 | 0.5272 |
| [ffd8ab7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51650456823) | 1033.525 | 1635.78 | 345.92 | 0.2413 |
| [fb996409](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651070788) | 1311.801 | 1412.43 | 365.76 | 0.3420 |
| [93fcf553](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651647036) | 1256.922 | 1465.74 | 354.14 | 0.2374 |
| [44f64b73](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652201694) | 989.731 | 1640.25 | 336.17 | 0.1531 |
| [7ecc0cd0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652773507) | 1311.766 | 1411.01 | 365.99 | 0.2070 |
| [02c6891e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653354194) | 1033.987 | 1630.11 | 353.64 | 0.1208 |
| [684a729b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653918327) | 1276.796 | 1450.88 | 353.44 | 0.3056 |
| [a1bda2f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51654459874) | 1310.151 | 1413.45 | 366.62 | 0.2422 |
| [06f937d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655045332) | 1308.436 | 1413.04 | 367.05 | 0.2144 |
| [da3f838c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655566295) | 1050.573 | 1625.60 | 357.67 | 0.1020 |
| [8f7a745f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656105423) | 1307.012 | 1410.00 | 366.95 | 0.5191 |
| [9adc037a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656813210) | 1308.227 | 1409.39 | 366.21 | 0.5547 |
| [b0066672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657289789) | 1312.615 | 1412.03 | 365.98 | 0.3460 |
| [2360278f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657884813) | 1310.875 | 1412.23 | 365.73 | 0.4891 |
| [6561fead](https://github.com/Layr-Labs/tpow.fast/actions/runs/51658488237) | 1309.207 | 1406.55 | 366.50 | 0.4970 |
| [320d2e0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51659053355) | 1310.544 | 1415.68 | 365.88 | 0.2896 |
| [29810068](https://github.com/Layr-Labs/tpow.fast/actions/runs/51659622338) | 1309.804 | 1417.50 | 366.02 | 0.3643 |
| [274d8a94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660182727) | 1310.753 | 1412.64 | 366.09 | 0.2923 |
| [1406677a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660763429) | 1306.677 | 1408.56 | 367.14 | 0.4114 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [8670f7d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661857741) | 755.006 | 1672.14 | 284.98 | 0.2182 |

## Address calculation

Each of the 32 panels gets one
aligned 2 MiB page containing
eight planes of 256 KiB. Each
plane consists of 64 sectors of
4 KiB. There are sixteen columns
and two layers to place in the
page.

Use four starting sectors 2, 4,
12 and 20 for the low two bits
of a column. Add 32 for column
bit two. For column bit three
add four to the plane number.
The first plane of a transfer is
even. For each of its two
consecutive planes take the four
sectors at the start, start plus
three, start plus six and start
plus nine.

For the four starting positions,
the parities of the selected
sector indices under the mask
0xab are one, zero, one and
zero. The choice of any of the
four sectors in a progression
leaves that parity unchanged.
Adding 32 flips it. The
consecutive plane changes sector
bit six which the mask ignores.
Moving by two planes flips bit
seven. The two layers use
opposite choices for that bit.
The probed orientation and the
layer role decide which of the
two layers takes the lower
plane. A wrong probe changes the
placement while the same
positions are still chosen by
the store and load.

The starts give disjoint
progressions within each half
plane. The highest sector start
is 52 and the last read is
sector 61. The full box length
of twelve sectors fits even at
the last start. The plane pair
starts at most at plane six
within each page and ends at
seven.

## Transfer and lifetime

In uint64 units the dimensions
are 256, 2, 64 and 256. The
three strides in bytes are 2048,
4096 and 262144. The box is 256
by 2 by 12 by 2 with steps 1, 1,
3 and 1. The transfer therefore
delivers 256 times 2 times 4
times 2 words of eight bytes in
the original shared order.
Multicast recipients and barrier
accounting stay the same.

I use the distance storage after
all its consumers finish. The
workspace in this configuration
has 112 MiB. The mapping fits
even with the maximum alignment
adjustment of 2 MiB less one
byte. Model-dependent work
remains inside the trial. A
kernel running 8192 blocks of
256 threads takes the existing
repacked W3 and W4 arrays and
scatters 2097152 vectors into
that aligned area. The front
weights still use the original
pairing. The linear arrays
remain available for the side
kernel and for the partial
loads. The role and placement
setup occurs before the weight
values are known.

## Executable checks

My first two schedules spilled
registers on both the large and
side paths. Three more removed
the large path spills but
retained side stack frames of 48
or 56 bytes. In the next three
builds I changed the descriptor
for the 1 by 2 kernel back to
linear. These compiled without
spills. The new constants moved
the addresses used in other
kernels. I moved the two
constant declarations after the
activation placement array and
tested three widths for each
lookup.

I used a pair of 32 bit
coordinates per entry. A table
of 1024 pairs corresponds to the
two layers, 32 panels and 16
columns. I compared this with
packing the pair in 16 and 32
bits. The smaller tables used
2304 and 4696 instruction slots
in the middle and square
kernels. The selected version
used 2280 and 4664, against 2224
and 4592 originally. In
particular it replaces 11 and 19
static two dimensional transfer
instructions with four
dimensional ones and adds as
many uniform constant loads. A
compact table could help the
constant cache, but it required
more instructions. These totals
include padding and multiple
paths. They cannot establish
actual cycles per visit.

All 67 other original CUDA
13.4.92 kernel bodies match the
original PR 1964. The two
changed bodies use 155 and 168
registers. The added scatter
uses 15 registers. I counted
1174 static integer matrix
instructions in both solvers.
There are no stack frames or
local bytes. I checked the
active preprocessed source for
the three descriptor arguments
and the order of the graph
launches. The assignments for
the previous two layers, the
cyclic side reader and the turn
schedule are unchanged.

I extracted the scatter
addressing, setup and transfer
coordinates from the submitted
source and used a separate
traversal of the encoded
dimensions and steps. I checked
2097152 possible alignment
residues, 8192 transfers and
16777216 vectors. The test
included both layer assignments,
fixed, alternating and mixed
page orientations. The checks
cover bounds, uniqueness, sector
parity and the full order in
shared memory. It ran with
address and undefined behavior
sanitizers. A separate set of
tests rejected 16 single errors
in the transfer geometry, phase
selection, address expressions
and coordinate lookup.

I checked the tensor dimensions,
alignment, box and traversal
settings against the driver
interface. Local checks do not
execute TMA or prove the
placement on the ranked device.

[CUDA driver tensor map reference](https://docs.nvidia.com/cuda/cuda-driver-api/group__CUDA__TENSOR__MEMORY.html).

The CUDA 12 build uses the
existing compatibility
configuration. All 68 native
kernel bodies matched the
earlier version with the same
stack size.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```

This independent check verifies the address construction for both
orientations at each page and both assignments of layers to halves.

```bash
python3 - <<'PY'
for swap in (0,1):
    for phase in (0,1):
        used=set()
        for layer in (0,1):
            for panel in range(32):
                for col in range(16):
                    s=(2,4,12,20)[col%4]+32*((col//4)%2)
                    w=panel*8+4*(col//8)
                    w+=2*((phase^swap^layer^col^(col//4)^1)&1)
                    assert s+12<=64 and w+2<=256
                    for j in range(8):
                        sector=64*(w+j//4)+s+3*(j%4)
                        assert sector//512==panel
                        assert (bin(sector&171).count('1')%2)==(phase^swap^layer)
                        assert sector not in used
                        used.add(sector)
        assert len(used)==8192
PY
```
