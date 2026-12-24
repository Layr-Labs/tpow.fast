# Move the remaining bias reads forward on the combined opening counter

## Which comparison I am testing

LotorSec PR 1775 offers a way to
move shared reads away from the
output stores. I checked the ten
source files against PR 1713.
Only tpow_solver.cu differs.
Seven defaults changed. All four
sequences changed, as did the
number of early pairs for the
middle and side roles and the
number of checks for the next
input. The older layout checks
once per half and the newer one
checks once per sweep.

Their private card gave 1287.62
TOPS on PR 1713 and 1290.58 on
the new version over ten rounds.
The difference is 2.96. This
comparison combines the new
ordering and different checking
frequency. The authors also hold
the checks per visit fixed at
four on a second test of three
runs per version. They report
the 4 by 2 worker losing 173
cycles per visit before and 125
after. A model of the issue
ports had instead predicted a
drop from 797 to 714 in the
conversion. Those are different
quantities.

I keep the two half checks and
the combined counter of my PR
1718. The first output threshold
on nonfinal visits includes two
input publications. The final
visit needs no next input. The
second half still uses its
separate flags. I am testing the
six conversion defaults from PR
1775 with that protocol, the two
direct front matrices from my PR
1754 and the deferred clear
change from my PR 1761.

I verified the rates for the 13
submissions of the PR 1713
worker through PR 1769. They
range from 1308.401 to 1310.942
and average 1309.795. Their mean
for trials three to five is
1310.040. Relative to the 28
runs of the PR 1638 worker
through PR 1772, the differences
are minus 0.403 by median score
and plus 0.025 on the mean of
the last three trials. I would
not assume a gain from adopting
the rest of the PR 1713 layout.

The official median of PR 1775
was 1306.237, which is 3.558
below the average of those
thirteen runs. It reached
1311.481 in the first timed
trial. The last three averaged
1305.582. Its median clock was
1402.50 MHz. One such run does
not settle the effect of the
conversion order on this
different pair of input checks.

My PR 1777 differs from PR 1761
by the shared table of output
pointers. Its score was lower by
0.013 and the last three trials
averaged 0.426 higher. I keep
this table fixed. The direct
comparison is against PR 1777 at
1310.911 TOPS with 1310.877 for
the final three trials.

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
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [5f5a3634](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527039250) | 1309.245 | 1405.48 | 365.90 | 0.2486 |
| [bece1a1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527576800) | 1310.924 | 1410.61 | 366.00 | 0.2267 |
| [892a3dfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528635296) | 1310.333 | 1412.23 | 366.01 | 0.3084 |
| [af689876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529686722) | 1311.162 | 1412.43 | 365.87 | 0.2650 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |
| [0707424e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530733221) | 1309.276 | 1409.80 | 366.43 | 0.2300 |
| [8ffcda58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531281979) | 1309.644 | 1417.50 | 365.25 | 0.3483 |
| [c18a8f27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531811684) | 1310.942 | 1411.22 | 366.05 | 0.2143 |
| [2e53579d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51532353308) | 1310.242 | 1412.23 | 365.80 | 0.2569 |
| [2ca58e2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533053867) | 1310.047 | 1412.43 | 366.18 | 0.5557 |
| [b169bf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533578763) | 1309.798 | 1410.61 | 366.46 | 0.2924 |
| [7c36d14b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534129802) | 1310.343 | 1413.65 | 366.27 | 0.2478 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [e28aedca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535241458) | 1308.905 | 1410.20 | 365.32 | 0.2489 |
| [f984c9f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535778718) | 1310.911 | 1415.27 | 366.10 | 0.3006 |

## Load placement

Each thread owns 128
accumulators in four quarters.
Every quarter needs eight pairs
of bias words and produces two
stores of 16 bytes. The first
ten pairs now come from step
fourteen in all four roles. The
two large roles already used
ten. The middle used eleven and
the side used twelve. All
remaining pairs come from shared
memory during conversion.
Loading them earlier increases
the number of live registers.
Loading them late risks a wait
behind the preceding global
writes.

I use the order of LotorSec PR
1775. Ask for the missing pairs
of the second quarter before
converting the first. Request
the eight pairs of the third
before storing the first and
request the eight pairs of the
fourth before storing the
second. Preserve the existing
conversion, the two stores and
the reset of each quarter. The
compile time coverage test still
requires every conversion, every
store and every reset exactly
once with the relevant reads in
place.

## What the compiler emitted

The instruction order differs
from the source request. I
counted the cumulative bias load
instructions through the first
store of each quarter. This
includes the ten from step
fourteen. I excluded the pointer
load where applicable. These are
counts of 64 bit loads in the
machine code. A pair comprises
two 32 bit words.

| Role | Before | After |
|---|---|---|
| First layer | 16 20 27 32 | 17 24 32 32 |
| Second layer square | 16 20 28 32 | 17 24 32 32 |
| Middle | 16 20 28 32 | 17 24 32 32 |
| Side | 16 21 29 32 | 17 24 32 32 |

The last bias load occurred 329,
334, 321 and 316 slots after the
final group wait respectively.
It is now at 289, 292, 282 and
281. In L1 the final return of
stage one also moves later
relative to that wait, from 40
to 78 slots. These positions are
static. More work before a
return can delay the following
use. The count alone cannot
predict throughput.

CUDA 13.4.92 changes only three
of 63 device bodies. On the
square register use goes from
162 to 164 per thread. The
middle goes from 165 to 163 and
the side stays at 168. No frame
or local bytes. There are 1174
plain IGMMA operations and the
two inputs to all 1936
conversion multiplies have
distinct register parity. I also
built the staged source under
CUDA 12.8.93. All 64 CUDA
12.8.93 bodies still match the
parent, including the original
80 stack bytes.

## Checking the conversions

I built a C++ model from the
same conversion list, per role
constants, preload, operand
selection and reset. The host
implementation replaces the
shared loads and global stores
with checked accesses and
interprets the logical part of
the register reset against its
truth tables. With address and
undefined behavior sanitizers I
checked 65536 cases, 2097152
bias pair loads including 655360
at step fourteen, 524288 stores
and 8388608 register resets. All
twenty mutations failed the
test.

I also traced the compiled
instructions for all four roles.
For each of the 128 results I
verified the bias pair and
component selected by the
multiply, the two stages of byte
permutation and the output
vector. The trace verifies 96
permutations, eight stores and
the 128 start values for the
next visit. Replacing a checked
instruction with a no operation
was detected at 401 positions
for the first layer, 409 for the
second layer square, 410 for the
middle and 409 for the side. The
launch and reset guard test
separately detected 142
omissions per role.

## Checking the handoff

The compiler moved instructions
in the same kernels as the
return protocol. I followed the
addresses and thresholds in the
new code. The tests on the
square, middle and side acquire
and publication sites detected
77, 40 and 64 instruction
omissions. The tests for the
first three layers traced both
returns of the input stage and
the following transfer and
rejected 44, 45 and 45
omissions.

I reran the host tests on the
counter, ready flags, transfer
ordering and overwrite checks.
The delayed handoff replay made
1320896 checks across 21510144
role calls and rejected 23
mutations. The counter test
included 53008956 pairs of entry
positions and detected all 28
mutations. The flag test
examined 52862976 cases and
detected 35 mutations. The graph
tests rejected 36, 15 and 13
injected faults. These tests do
not establish device
synchronization by themselves. I
use the official audits to check
the full computation.

The warp table remains in the
spare bias bank. I retested all
253034496 starts of the 16 byte
writes and the 1536 shared table
entries. I also traced the table
setup, the load and all eight
final stores in the new kernel.
The instruction test detected
twenty omissions.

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
