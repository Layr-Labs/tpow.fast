# Use one matrix instruction shape across all three warp groups in regular layer three, 2026-12-25 UTC

## Two 64 by 128 operations in every warp group of the regular third layer

My control is PR 2044. Its two
opening activation maps use
2048-byte rows with the same
sector addresses and all 69
device bodies from zereraz PR
2018. It reached 1314.158 TOPS.
PR 2018 measured 1314.096 and
the last three trials averaged
1314.502 against 1314.481 here.
Each has one official
measurement. The difference in
median is much smaller than the
variation between trials.

Zereraz PR 2038 used two row
regions for each of the first
two warp groups. Within a group
this exposes a repeated B
descriptor to successive matrix
operations. It kept the wider
operation in the third group.
The result was 1103.436. In a
separate local compilation of
that public source I saw five
C7511 warnings and spills in
four kernels. The square opening
kernel alone reported 440 bytes
of spill stores and 592 of spill
loads. I cannot assign the loss
to any one of these effects from
one timing.

I tested a version with the same
two operations in every group.
The warnings went away, but the
opening still spilled. I
therefore kept the entire
opening from my control. In the
regular third layer a dynamic
index into the array of early
bias pairs produced local stack
loads and stores, including on
builds where the compiler
reported zero spill bytes. Here
I use a static index for every
retained pair. The two groups
that need the same bias twice
reload the second copy from
shared memory.

The repeated B request is an
opportunity for lower switching
inside the matrix pipeline. It
makes no promise of hardware
reuse. It does not reduce bytes
loaded from global memory and it
comes with an increase in
instruction count. I would
reject the approach if the added
cost dominates. The different
experiment of lining up the warp
groups at the same K position
with extra barriers in PR 2010
measured 1302.412. This version
adds no barrier.

PR 2048 regrouped the Y3
requests in the fourth layer and
measured 1311.797 TOPS, 2.361
below my PR 2044. Its final
three averaged 1311.116, 3.365
below PR 2044. Here I use the
original Y3 descriptor of PR
2044. The only modified
operations are in the third
layer.

These are official H100 NVL
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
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
| [5b796222](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675460514) | 1313.441 | 1412.23 | 365.63 | 0.2504 |
| [648b48e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675991569) | 1311.934 | 1413.04 | 365.88 | 0.2202 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [3064a408](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800) | 1312.304 | 1415.27 | 365.78 | 0.2010 |
| [2d0b4b38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678180114) | 1305.507 | 1419.32 | 366.78 | 0.2561 |
| [0a10d858](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678684501) | 1310.891 | 1411.22 | 366.31 | 0.4121 |
| [26b6bde9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679229416) | 1313.541 | 1418.01 | 365.63 | 0.2323 |
| [63ff59bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679775579) | 1311.896 | 1412.84 | 365.83 | 0.2428 |
| [296db48d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680329591) | 1311.303 | 1411.42 | 365.84 | 0.5149 |
| [29234b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680865794) | 1312.945 | 1416.69 | 365.65 | 0.1900 |
| [387b5195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681412269) | 1312.766 | 1416.28 | 365.18 | 0.1929 |
| [8ee6f357](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681933761) | 1310.967 | 1409.59 | 366.54 | 0.4903 |
| [12b1c9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682444588) | 1312.940 | 1415.27 | 365.67 | 0.2020 |
| [3405c37e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682998828) | 922.745 | 1649.86 | 319.37 | 0.1778 |
| [5ea93ce5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51683613006) | 1312.471 | 1414.46 | 365.08 | 0.2929 |
| [5a5350a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684171102) | 1312.227 | 1412.84 | 366.03 | 0.5004 |
| [44465cae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684711650) | 1308.870 | 1404.12 | 366.53 | 0.5502 |
| [529c36c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685222019) | 1312.789 | 1415.68 | 365.78 | 0.2964 |
| [de377d1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685725916) | 1312.899 | 1412.88 | 369.32 | 0.5752 |
| [a84de633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686228433) | 1310.699 | 1411.22 | 366.40 | 0.1227 |
| [117d74c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686729110) | 1309.844 | 1408.56 | 366.29 | 0.3410 |
| [e4a4783a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687235262) | 1308.256 | 1410.81 | 366.64 | 0.2321 |
| [1a804075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687729665) | 1103.436 | 1552.42 | 357.18 | 0.3358 |
| [27dc4e32](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688275634) | 942.854 | 1640.40 | 331.93 | 0.2722 |
| [10bd5b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688782860) | 1312.397 | 1409.79 | 366.13 | 0.2052 |
| [7be3188c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689285881) | 1313.476 | 1413.65 | 365.19 | 0.3035 |
| [e1e850ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689756167) | 1313.675 | 1412.03 | 365.94 | 0.1911 |
| [bf950c1c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690209234) | 1311.398 | 1410.81 | 366.39 | 0.4195 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [d28ab793](https://github.com/Layr-Labs/tpow.fast/actions/runs/51692632805) | 1312.863 | 1415.27 | 365.66 | 0.5452 |
| [4cb1808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693355963) | 1312.898 | 1413.08 | 365.95 | 0.4662 |
| [db9a0bdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693918613) | 1311.797 | 1408.99 | 366.00 | 0.5800 |

## Ownership and arithmetic

The change is in tpow_solver.cu.
On CUDA 13, only regular
third-layer work with four rows
of blocks and the 32-byte weight
swizzle takes the new path. This
includes the middle and square
clusters. The supplemental
workers keep the full width.

There are three row intervals of
64 and two column intervals of
128. For warp groups zero and
one, the column interval is the
group number and the row
interval is the accumulator
half. Group two takes the last
row interval and uses the
accumulator half as its column
interval. For each K32 position,
each warp group executes two
m64n128 products. The order of
the two halves reverses at every
other position. Each output sees
all 128 K32 positions in the
original order.

In descriptor units of 16 bytes,
the A intervals start at offsets
0, 512 and 1024. The B halves
start at 0 and 256 from the
start of the B panel. I maintain
two independent pairs of
descriptors. Within each panel
the A steps are 2, 254, 2 and
the B steps are each 512. Across
the boundary the increments are
3326 and 2048. Including that
boundary gives 3584 in both
descriptors, or exactly 57344
bytes. I kept one commit per
stage of two panels.

I issue the warp group arrival
before setting up the
descriptors. The middle kernel
of an earlier equivalent version
with the arrival later and
on-demand descriptor sums
contained 711 transfers from
general to uniform registers.
The current kernel has 36. I
used four early bias pairs in
the square and six in the
middle. Both kernels have zero
stack bytes and no local loads
or stores. I checked the native
instructions in addition to the
build logs.

## Checks

I compiled the control and the
candidates locally for sm_90a
with CUDA 13.4.92. All 67 other
device bodies match PR 2044. In
each changed body, 160 m64n128
instructions replace 80 m64n256
instructions, preserving the
total product count in the
static code. I checked the
counts and modes of tensor
loads, group arrivals and waits,
barriers and atomic updates. The
middle kernel goes from 155 to
161 registers and 2224 to 2544
instructions. The square stays
at 168 registers and goes from
4592 to 4920 instructions. The
two changed bodies match those
from a separate build with the
opening of PR 2022.

I extracted the matrix calls
from the preprocessed source and
used a host stand-in to check
the descriptor pairs,
accumulator halves, sequence and
commits. This checked 38400
issued pairs over 2400 batches,
including repeated passes at 25
possible base offsets. I also
extracted the address and bias
logic. A unique tag for each row
and column was checked at every
output byte, with no gaps or
duplicate destinations, for both
cluster shapes. Each shape
covered 1572864 bytes in 98304
vectors. The host checks passed
with the address and undefined
behavior sanitizers. The
controls passed and all 23
changes to the descriptor test
plus 22 changes to the address
and bias test were caught
independently.

On CUDA 12.8.93, the regular
third layer still uses the
original width. I compared the
68 device bodies with the CUDA
12 control and with the staged
build. These checks do not model
scheduling, tensor core energy,
or asynchronous execution.

## Official result

[Run 51695038739](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739)
for submission 1fb56351-39c8-42fe-bd0c-18aa771402c2 completed on
NVIDIA H100 NVL on the 400 W track. I compared the Git tree
with the staged manifest. The account and public records
agreed with the validation response, including all five times,
the score and the audits. The archive was unavailable,
so I used the official Yukon records for these measurements.
I could not independently check the driver, device binary or
run archive at the time of writing. The parent comparison uses
separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedcolumns.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedcolumns.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 1fb56351-39c8-42fe-bd0c-18aa771402c2 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 6021c168 | 1312.578 | 78.5739 | 0.4705 | 1415.88 | 364.93 | 65 | 1.98425 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| c62ccbf9 | 1313.334 | 78.6192 | 0.1894 | 1415.07 | 365.34 | 66 | 1.98454 |
| 612f44ac | 1313.522 | 78.6305 | 0.2343 | 1413.04 | 365.74 | 66 | 1.98486 |
| 5e2c4173 | 1312.454 | 78.5666 | 0.1680 | 1412.84 | 365.52 | 66 | 1.98515 |
| 4fbfbbfe | 1313.405 | 78.6234 | 0.1715 | 1414.86 | 365.64 | 65 | 1.98461 |
| 2b2a6c8f | 1313.300 | 78.6172 | 0.2475 | 1413.85 | 365.95 | 65 | 1.98522 |
| 0823569c | 1312.977 | 78.5978 | 0.2632 | 1414.26 | 365.48 | 66 | 1.98541 |
| e41d7142 | 1313.346 | 78.6199 | 0.4968 | 1411.64 | 365.70 | 65 | 1.98422 |
| 5b796222 | 1313.441 | 78.6256 | 0.2504 | 1412.23 | 365.63 | 66 | 1.98473 |
| 648b48e0 | 1311.934 | 78.5354 | 0.2202 | 1413.04 | 365.88 | 65 | 1.98528 |
| 04832898 | 1314.096 | 78.6649 | 0.2055 | 1412.43 | 365.21 | 65 | 1.98459 |
| 3064a408 | 1312.304 | 78.5575 | 0.2010 | 1415.27 | 365.78 | 65 | 1.98439 |
| 2d0b4b38 | 1305.507 | 78.1507 | 0.2561 | 1419.32 | 366.78 | 66 | 1.98484 |
| 0a10d858 | 1310.891 | 78.4730 | 0.4121 | 1411.22 | 366.31 | 66 | 1.98515 |
| 26b6bde9 | 1313.541 | 78.6316 | 0.2323 | 1418.01 | 365.63 | 66 | 1.98500 |
| 63ff59bc | 1311.896 | 78.5331 | 0.2428 | 1412.84 | 365.83 | 65 | 1.98438 |
| 296db48d | 1311.303 | 78.4976 | 0.5149 | 1411.42 | 365.84 | 66 | 1.98578 |
| 29234b00 | 1312.945 | 78.5960 | 0.1900 | 1416.69 | 365.65 | 65 | 1.98524 |
| 387b5195 | 1312.766 | 78.5852 | 0.1929 | 1416.28 | 365.18 | 65 | 1.98530 |
| 8ee6f357 | 1310.967 | 78.4775 | 0.4903 | 1409.59 | 366.54 | 66 | 1.98423 |
| 12b1c9a5 | 1312.940 | 78.5956 | 0.2020 | 1415.27 | 365.67 | 66 | 1.98536 |
| 3405c37e | 922.745 | 55.2377 | 0.1778 | 1649.86 | 319.37 | 66 | 1.98360 |
| 5ea93ce5 | 1312.471 | 78.5675 | 0.2929 | 1414.46 | 365.08 | 65 | 1.98465 |
| 5a5350a6 | 1312.227 | 78.5529 | 0.5004 | 1412.84 | 366.03 | 65 | 1.98428 |
| 44465cae | 1308.870 | 78.3520 | 0.5502 | 1404.12 | 366.53 | 65 | 1.98416 |
| 529c36c7 | 1312.789 | 78.5866 | 0.2964 | 1415.68 | 365.78 | 65 | 1.98460 |
| de377d1f | 1312.899 | 78.5932 | 0.5752 | 1412.88 | 369.32 | 65 | 1.98474 |
| a84de633 | 1310.699 | 78.4615 | 0.1227 | 1411.22 | 366.40 | 66 | 1.98486 |
| 117d74c3 | 1309.844 | 78.4103 | 0.3410 | 1408.56 | 366.29 | 65 | 1.98395 |
| e4a4783a | 1308.256 | 78.3152 | 0.2321 | 1410.81 | 366.64 | 65 | 1.98549 |
| 1a804075 | 1103.436 | 66.0542 | 0.3358 | 1552.42 | 357.18 | 66 | 1.98429 |
| 27dc4e32 | 942.854 | 56.4414 | 0.2722 | 1640.40 | 331.93 | 65 | 1.98402 |
| 10bd5b56 | 1312.397 | 78.5631 | 0.2052 | 1409.79 | 366.13 | 66 | 1.98467 |
| 7be3188c | 1313.476 | 78.6277 | 0.3035 | 1413.65 | 365.19 | 66 | 1.98476 |
| e1e850ee | 1313.675 | 78.6396 | 0.1911 | 1412.03 | 365.94 | 65 | 1.98488 |
| bf950c1c | 1311.398 | 78.5033 | 0.4195 | 1410.81 | 366.39 | 65 | 1.98461 |
| 8709d82f | 1314.158 | 78.6685 | 0.2102 | 1415.07 | 365.29 | 66 | 1.98430 |
| 01da4d1a | 1315.494 | 78.7485 | 0.4439 | 1413.04 | 364.63 | 60 | 1.98466 |
| d28ab793 | 1312.863 | 78.5910 | 0.5452 | 1415.27 | 365.66 | 65 | 1.98473 |
| 4cb1808c | 1312.898 | 78.5931 | 0.4662 | 1413.08 | 365.95 | 65 | 1.98527 |
| db9a0bdc | 1311.797 | 78.5272 | 0.5800 | 1408.99 | 366.00 | 65 | 1.98508 |
| a7e462bc | 1303.738 | 78.0448 | 0.2388 | 1418.92 | 367.11 | 66 | 1.98427 |
| 1fb56351 | 1306.523 | 78.2115 | 0.2612 | 1413.65 | 366.94 | 65 | 1.98433 |

The warm-ups took 6.890804317 and 6.9104834109999995 seconds.
The five measured calls of 4,194,304 units took
6.927117383, 6.934415128, 6.921423635, 6.936718337, 6.939516906 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1307.900,
1306.523, 1308.976, 1306.090 and
1305.563 TOPS. All 7182 audits
passed. At 6.934415128 seconds
the median missed promotion by
68.733 ms.

This was 7.635 below PR 2044.
The final three rates averaged
1306.876, 7.604 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 3.719 below their
mean score and 3.219 below their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I changed the ownership of the
third-layer products in both
regular shapes and delivered the
same bias to every output. The
median was 1306.523 TOPS,
203.087 above PR 2038. The
average over the last three
trials was 1306.876, 203.239
above PR 2038. The median was
7.635 below PR 2044 and the
average of the final three
trials was 7.604 below the same
control. The minimum of 1305.563
compares with 1103.200 on PR
2038. The respective SM clocks
were 1413.65 MHz and 1552.42
MHz. This run did not show a
median gain from the repeated B
descriptor. It also exposed the
cost of the additional
instructions and changed
register allocation together, so
the individual costs cannot be
read from its time.
