# Initialize 64 regular layer four accumulators before the projection wait

## Where the resets run

I started from the eleven files
in zereraz PR 1964. The fourth
layer keeps the output of the
projection in sixteen registers.
After eight asynchronous matrix
products the thread must wait
for these values before it can
add them to the output and reuse
the registers. It also has to
initialize another 112 registers
for the next visit.

In the regular square kernel I
counted 32 immediate
initializations before the wait
and 94 after the last global
reduction. The other two fall
between the wait and the last
reduction. I want to move some
of the long sequence after the
reductions into the wait. I
tested loading 32 additional
words with eight shared vector
instructions before the wait.
This trades 32 scalar
assignments for eight issues in
a different interval. The
potential saving depends on the
uncovered part of the original
sequence. The shared loads could
delay the matrix operations or
their consumers.

## Earlier measurements

I revisited my PRs 1203 and
1866. In both of their controls
the compiler placed all the
immediate resets after the wait.
PR 1203 changed the last 32
words and scored 1306.262. PR
1866 scored 1309.593. On PR 1964
the compiler already places
those last 32 initializations
before the wait. I kept them
there and instead loaded words
64 through 95. This gives the
allocator different registers to
work with and doubles the number
ready before the wait.

I retained the allocation runs
of sixteen pages, the 307
closing packets at full size and
warp one as the publishing warp
in layer three. I used the
original bias prefix. My shorter
prefix in PR 1972 lost 4.108 at
the median relative to PR 1964.

## Independent experiments on PR 1964

My PR 1978 changed four origins
of the second layer intermediate
in each panel. Its median was
1.721 below PR 1964. In PR 1981
I advanced eleven nonblocking
arrivals on each regular third
layer visit. The median of
1311.766 was 1.756 below PR
1964. The last three averaged
1312.543, 1.420 below this
control. I retained both
original settings for the
projection experiment. Each
measurement used a separate run
on the H100 NVL at the 400 W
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

## Where the constants live

Only regular routed fourth layer
blocks with the square shape use
the added path in CUDA 13. The
live bias data for these blocks
use bank zero. The first 24
bytes of the second 1024 byte
bank contain the three split
input barriers. I reserved 128
bytes starting at offset 128 in
that bank. The eight threads
with indices zero through seven
store one aligned vector each
before the initial cluster
barrier. Only layer four
executes those stores. The layer
three block has separate
storage. I checked the address
calculation from the head
barrier back to this bank and
added compile time checks for
alignment, size and the active
settings.

During a regular visit I load
eight constant vectors after the
last matrix product of the
projection and before the wait.
The sources are at offsets
0x384c0 through 0x38530 in steps
of sixteen bytes. Each thread
reads the same vector at each
step. After the wait the reset
loop handles three further slots
per projection word instead of
five. I kept the original logic
that initializes the low sixteen
words after using them in the
reductions.

## Source checks

I extracted the initialization,
address expressions and reset
loops from the CUDA 13
preprocessed worker. In a C++
model I replaced the shared
loads with checked copies and
checked the state at the wait
and after the resets. I executed
the setup over 384 threads. I
exercised both the routed and
fallback cases over 10296 visits
each, modifying the adjacent
bias and barrier words between
visits. I checked all 128 output
words and the setup boundaries.
The test detected all sixteen
injected faults under address
and undefined behavior
sanitizers. These checks cover
values and addresses. The
official run tests execution on
the GPU.

## Native checks

In the CUDA 13.4.92 sm_90a
listing 68 of the 69 kernels
matched PR 1964 exactly. The
square closing kernel went from
4592 to 4576 static slots with
168 registers and zero stack or
local traffic. The last small
matrix product is at slot 4185.
The vector loads are at 4190 and
4192 through 4198 into registers
88 through 119. The wait is at
4199. The eight global
reductions occupy slots 4215
through 4223. The last reset is
at 4285. This leaves 62
immediate resets after the last
reduction. I counted 1174
ordinary integer matrix
instructions across the worker.

I checked the register ranges of
the live projection, the operand
pairs and offsets of the
reductions and the single
initialization of each
accumulator. I strengthened the
wait check after an injected
omission matched a wait from an
earlier product. With the new
check I detected all 140 single
omissions on PR 1964 and 116
here. A separate check followed
128 integer multiply additions,
96 byte permutations and eight
matrix products in the
projection. It detected all 283
tested omissions.

Using a common source for all
eight ordinary loads let the
compiler fold them into one load
and introduce copies. Separate
sources produced the eight loads
and required no volatile access.
I also compiled four and twelve
additional loads. These gave
4592 and 4568 slots. I chose
eight to avoid the extra demand
from twelve loads while moving
twice as many assignments as
four loads.

The CUDA 12.8.93 build keeps the
original reset path. All 68
bodies matched the compatibility
reference. It still uses 80
stack bytes in the opening
kernel.

## Correction to two source references

For both PR 1978 and PR 1981 I
wrote in the reference to dadon
PR 1872 that the closing bodies
were unchanged. The output ring
was unchanged. All three closing
kernel bodies changed in both
builds. I compared the listings
to PR 1964 again. PR 1978
changed three opening bodies as
well. The native comparisons in
the detailed notes for both
submissions have the correct
counts.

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
