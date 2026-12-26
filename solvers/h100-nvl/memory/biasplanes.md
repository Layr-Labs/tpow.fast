# Read four bias words with a matrix load in the opening squares

## Load four bias words with a matrix instruction

My PR 2444 tested readiness
without a sleep hint in the
opening groups. It measured
1309.740 TOPS, 4.935 below its
PR 2157 control, and averaged
1309.909 over the final three. I
did not carry that variant
forward.

I returned to my PR 2157. In
each regular four by four
opening square the column stays
fixed across visits. The
original bias transfer arrives
in the first bank at step two of
the first visit. The second bank
is free for this shape. At that
step, after the wait, each of
256 threads deposits one word in
the spare bank. All 384 threads
synchronize there once. No other
step writes the new table.

In every row of eight words I
put the four x words first and
the four y words next. For each
adjacent pair of rows the four
sets of eight lanes provide four
addresses to one matrix load.
The addresses are 16 bytes
apart. Each set repeats its
address eight times. As
specified for m8n8.x4.b16 in the
NVIDIA PTX ISA, a group of four
adjacent destination lanes takes
a row and each lane gets one 32
bit word per matrix. This yields
x and y for one bias pair
followed by x and y for the next
pair. The consumer keeps its
original exchange of x and y.

The first version retained ten
early pairs and spilled. I
reduced the count to eight. Four
matrix reads at step fourteen
and twelve in conversion replace
32 ordinary pair reads per role.
I tried two orderings with eight
pairs and verified identical
machine code. A separate version
that used matrix loads only on
the ten early pairs still needed
44 pair reads across the two
roles. The full version may
still lose if the matrix loads
create more conflicts or compete
with the products. I used the
following ranked measurements
for comparison.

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
| [a506ae22](https://github.com/Layr-Labs/tpow.fast/actions/runs/51872283619) | 1306.349 | 1414.32 | 366.96 | 0.1538 |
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
| [3187fd8c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51943582854) | 1312.451 | 1415.07 | 365.91 | 0.4455 |
| [a28477e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51944005452) | 1313.103 | 1414.26 | 365.49 | 0.1399 |
| [8c507a83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51944409200) | 1309.675 | 1409.80 | 366.51 | 0.4356 |
| [07bea1da](https://github.com/Layr-Labs/tpow.fast/actions/runs/51944996096) | 1312.493 | 1406.55 | 366.34 | 0.6732 |
| [cab5e8ce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51945423650) | 1312.284 | 1412.03 | 365.58 | 0.1746 |
| [6c55a201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51945844049) | 1310.914 | 1412.03 | 366.40 | 0.3400 |
| [6ae0dafb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51946272455) | 1307.682 | 1407.57 | 366.66 | 0.4237 |
| [44c59763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51946939390) | 1314.469 | 1417.60 | 365.44 | 0.4036 |
| [104abce3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51947376761) | 1310.944 | 1413.65 | 366.12 | 0.2706 |
| [96fb36d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51948144417) | 1312.079 | 1413.65 | 365.59 | 0.7340 |
| [58e77343](https://github.com/Layr-Labs/tpow.fast/actions/runs/51948575575) | 817.186 | 1772.29 | 350.68 | 0.1770 |
| [ebdb91f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51949065707) | 1310.518 | 1405.27 | 366.51 | 0.1754 |
| [a16542bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51949471336) | 1312.604 | 1413.85 | 365.90 | 0.1808 |
| [0efa5038](https://github.com/Layr-Labs/tpow.fast/actions/runs/51950334059) | 1314.086 | 1414.46 | 365.32 | 0.8031 |
| [95d98f81](https://github.com/Layr-Labs/tpow.fast/actions/runs/51952677129) | 1311.259 | 1415.68 | 365.01 | 0.8018 |
| [4364c2b3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51953554537) | 1311.665 | 1410.81 | 365.97 | 0.8290 |
| [c40cddd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51953981659) | 1308.453 | 1403.11 | 367.30 | 0.6028 |
| [17d8d829](https://github.com/Layr-Labs/tpow.fast/actions/runs/51954579143) | 1312.587 | 1408.99 | 367.61 | 0.8219 |
| [ab10d79b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51955034296) | 1309.740 | 1416.78 | 366.02 | 0.1423 |
| [1bdac4da](https://github.com/Layr-Labs/tpow.fast/actions/runs/51955468197) | 1312.623 | 1419.32 | 365.44 | 0.2478 |
| [692fc5d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51956076110) | 1312.627 | 1409.80 | 366.13 | 0.7289 |
| [87ec526e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51956686960) | 1313.235 | 1415.75 | 366.22 | 0.4983 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Checks

I compared all eleven source
files with my PR 2157 and
checked both CUDA 13 expansions.
The only modified kernel is the
opening square. It has 4304
instructions and uses 166
registers with no spills. It has
32 matrix loads of four words
with all 16 offsets present in
each role, 128 signed integer
matrix products and the original
transfer count. All 68 other
CUDA 13 bodies and all 68 CUDA
12 bodies match PR 2157. The
staged CUDA 12 build also
matches. I ran the repository
checks and both eight-unit host
tests.

I extracted both address
functions, the byte offsets, the
load counts and the ordering
from the device expansion. For
both roles and all lanes I
checked the shared indices, the
untouched primary bank, the
bounds, register order and both
uses of each bias. The model
checked 6291456 bias inputs and
corresponding output bytes over
128 visits. It also checked
98304 signed dot products of
length 4096 against a wider sum
and caught eight injected
mapping faults. The optimized
and sanitizer runs agreed. The
model does not measure bank
conflicts or cover hardware
synchronization.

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
