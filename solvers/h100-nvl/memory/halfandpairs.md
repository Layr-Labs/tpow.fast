# Check each half of X1 together and fetch the next bias pairs before the current stores

## Evidence

LotorSec PR 1596 reported 241
lost cycles for L1 and 279 for
L2 on the slowest groups they
studied on another H100 NVL.
They reported 219 and 257 after
changing the input flag reads
alone, then 172 and 193 when
also changing the conversion,
bias prefetch and reset order.

The official median was 1307.319
at 1404.25 MHz. With a further
change to the projection order,
the same opening ran in PRs
1638, 1642 and 1647. Those
medians averaged 1310.033.
I checked the ten worker files
and all five measurements in
each case. The latter three
versions differ only in a
comment at the end of one file.

My PR 1604 changed the producer
and reader together. It used
two adjacent words per half
and a shorter publication
sequence. Its median was
1308.643. PR 1648 by espitau
reduced the publications in
a different way and measured
1309.957. I matched the nineteen
files outside memory and the
five trial rates for PR 1648.

Here I use a four word read on
the existing producer layout.
The only other change is the
order of the shared reads and
stores in the opening. The
closing keeps the interleaved
projections of my PR 1650 with
the row credits and explicit
retained weights.
This version of the closing
stage scored 1309.978 in my
PR 1653 with a last three
average of 1310.037. All 7182
audits passed. I kept it fixed
for this comparison.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [41862121](https://github.com/Layr-Labs/tpow.fast/actions/runs/51370769153) | 1309.768 | 1413.85 | 366.05 | 0.1621 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [fd65ca02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51385842626) | 1309.688 | 1411.62 | 366.57 | 0.0846 |
| [9fb4f456](https://github.com/Layr-Labs/tpow.fast/actions/runs/51391214522) | 1310.010 | 1412.03 | 366.35 | 0.1546 |
| [0af1597b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51392749771) | 1310.381 | 1413.65 | 366.58 | 0.3445 |
| [268ff860](https://github.com/Layr-Labs/tpow.fast/actions/runs/51395593646) | 1309.376 | 1411.82 | 366.70 | 0.2077 |
| [a9584998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51409443920) | 1308.470 | 1413.85 | 366.95 | 0.2286 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f50af4f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435138054) | 1307.804 | 1408.99 | 366.71 | 0.1127 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [80983d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438874806) | 1308.643 | 1411.82 | 366.65 | 0.3643 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [152b504a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51440938011) | 1308.895 | 1413.45 | 366.31 | 0.5050 |
| [4838c2bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51442959231) | 1303.529 | 1411.85 | 367.59 | 0.3896 |
| [39d958e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51443592378) | 1309.167 | 1411.82 | 366.44 | 0.1217 |
| [07818e3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51447039626) | 1309.164 | 1411.42 | 366.40 | 0.2615 |
| [d47a7e70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51452796924) | 1308.856 | 1410.20 | 368.91 | 0.2508 |
| [251a566d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51453418274) | 1309.626 | 1407.33 | 366.48 | 0.3330 |
| [b4e53e82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455259833) | 1309.940 | 1415.88 | 365.90 | 0.0859 |
| [c53c22d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51457139564) | 1310.135 | 1411.62 | 366.29 | 0.2559 |
| [945eb6cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458333185) | 1309.269 | 1411.01 | 366.26 | 0.2898 |
| [0442d84d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458906703) | 1310.301 | 1411.23 | 366.57 | 0.2434 |
| [ddd32b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51459543821) | 1309.970 | 1410.20 | 366.25 | 0.2160 |
| [ba21c9a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460165255) | 1307.726 | 1412.03 | 366.53 | 0.2255 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [f050b374](https://github.com/Layr-Labs/tpow.fast/actions/runs/51461358576) | 1308.656 | 1407.95 | 369.41 | 0.2233 |
| [df583862](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462140851) | 1306.609 | 1407.77 | 366.83 | 0.5526 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [db8ed97f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463843287) | 1308.123 | 1413.65 | 366.78 | 0.3202 |
| [1669e4b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51464439803) | 1309.141 | 1412.84 | 366.05 | 0.2948 |
| [10084ec8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465000394) | 1306.492 | 1415.47 | 367.16 | 0.3066 |
| [a767e4c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465561494) | 1309.455 | 1411.62 | 367.04 | 0.2452 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [522fbeee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466801834) | 1309.957 | 1412.84 | 366.47 | 0.1565 |
| [44054d42](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467369195) | 1306.819 | 1417.50 | 366.77 | 0.1066 |
| [78917eac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467941827) | 1310.425 | 1410.81 | 366.17 | 0.2196 |
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [a038125a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469012696) | 1306.156 | 1411.22 | 366.94 | 0.1524 |
| [00a383a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469537599) | 1309.978 | 1410.00 | 366.25 | 0.1408 |

## Waiting for a half

Each visit has four sweeps of
the embedding. Two columns fill
a pair of rows in each sweep.
Each column handles two adjacent
steps. One release store per
writer follows barrier four
across the 256 writer threads.
The order reverses on odd visits.
The same thread publishes the
earlier and later sweep of each
half. Seeing the last publication
of a column therefore covers
the earlier sweep too.

There are sixteen words per
visit. For logical row r use
pair p equal to r divided by two
rounded down. The two column
flags of the second sweep of a
half are words p and p + 2 in
one aligned group of four.
They start at offsets 4 and 12
in the visit. Each flag changes
once from zero to one. The
individual reads in the vector
can complete independently.
Both must be one before the
async proxy fence.

The first check is in the
initial issuer. The next one
follows step six when the first
eight inputs are already posted.
Step fourteen checks the next
visit only if there is another
one. The other warp returns the
space after seeing the final
transfer of that half. I kept
all 32 required returns before
the producer can reuse it.

## Order of the conversion

Only tpow_solver.cu changes.
On CUDA 13 the regular opening
uses a window of 32 bias pairs.
Ten pairs on the square groups
and eight on the smaller groups
are already present. Each group
of 32 sums consumes eight pairs.

After computing these sums I
request the next eight pairs
using shared loads. Skip the
first two of the next group if
already held. Skip all eight at
the end. Pack and store the
current group and proceed to
the next one. Each lane l in a
group of four takes two words
at 8h + 2l and 8h + 2l + 1 for
pair h. The input of these loads
stays fixed for the life of each
block. I kept the destination
of every store and the reset
sources of all 128 sums.

## Code generation

I counted static instruction
slots from the final matrix
wait to the last read and store
in each conversion on CUDA
13.4.92. A smaller count does
not measure elapsed cycles.

| Role | Last read before | After | Last store before | After |
|---|---:|---:|---:|---:|
| L1 | 210 | 216 | 306 | 305 |
| L2 square | 214 | 211 | 307 | 305 |
| L2 middle | 213 | 218 | 305 | 313 |
| L2 side | 208 | 208 | 298 | 298 |

The square kernel uses 165
registers and 4104 slots,
down from 166 and 4128.
The middle kernel uses 158
registers in place of 159 and
keeps 1768 slots. All 62 other
bodies match. There are 1174
plain matrix instructions, no
spills and 1936 conversion
multiplies with opposite input
parity out of 1936. CUDA 12.8.93
matches all 64 kernels in the
control.

## Checks

I ran a model using the actual
publisher and reader expressions
for all pair and lane choices,
the start, steady visits and the
last half. There were 42319872
cases, 10598272 issue decisions,
1321280 successful flag checks,
4624644 vector attempts and
1321344 credit returns. These
are artificial retry sequences.
The check caught 35 injected
faults. The compiled checks of
the reads, fences, releases and
addresses rejected 94 reader
and 20 publisher omissions.

I replayed 65536 conversions
over 8388608 sums, 2097152
packed words, 1507328 pair reads
and 41184 visits. I checked the
order of the pairs, addresses,
the state of the retained values
and all 128 resets. It caught
22 injected faults. I ran both
models under address and undefined
behavior sanitizers.

I traced the compiled register
values to the eight stores and
all subsequent resets. These
checks caught 399, 402, 402 and
402 instruction omissions in
table order. I compared 9216
first input transfers covering
113246208 bytes. On the closing
path I repeated the 639232
first requests across the four
clusters, the 2556896 phase
checks and the model of the
three projections. Both host
suites passed.

## Decision

Compare all five rates with the
retained weight control and its
parent. The larger reads and
earlier waits can cost more than
the smaller number of checks
saves. The middle group also
issues its last store later in
the compiled sequence.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
