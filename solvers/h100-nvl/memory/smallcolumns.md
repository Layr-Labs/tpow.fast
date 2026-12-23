# Use the square L2 reset spacing in the two smaller L2 groups

## Evidence

My control is the eight page
input from PR 1502 with the host
scheduling from PR 1483. PR 1510
and PR 1511 used identical solver
files and their two medians averaged
1310.327 TOPS.

In PR 1453 LotorSec reported
0.19 TOPS with an uncertainty
of 0.19 for using a quarter of
the groups in the middle and
side clusters. That test also
cost 18 cycles with uncertainty
of two. I cannot infer a win
from those numbers.

In PR 1461 akki-rock05 extended
the spacing from my PR 1457
to the narrow groups. They used
one in eight for L2 in place of
one in two. They changed the L3
middle group, the projection ring
and the byte packing as well.
The median was 1305.986.

I am testing only the narrow L2
change on the newer input layout.
The interval between visits matters
here because L1 waits on the last
reader. These eight middle and
eight side blocks compute the last
four column tiles in each row
of every strip.
There are 10296 visits per block
in a full bundle. A change of ten
cycles on the critical path at
1415 MHz would be about 73 us
per full bundle. It could also
disappear behind the larger groups.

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
| [116d3a54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51421597862) | 1310.374 | 1414.05 | 366.02 | 0.1625 |
| [ec5a8a0a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51423919056) | 1310.710 | 1413.65 | 366.25 | 0.3781 |
| [ffce813b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429039359) | 1310.405 | 1412.84 | 366.91 | 0.2471 |

## Change

Only tpow_solver.cu differs.
On CUDA 13 I select the online
L2 groups with two columns.
They both instantiate the default
role in hidden_pipe_l12_body.
The side kernel runs this code
only for the first four pairs.
The two pairs making the inputs
are unchanged. Both square groups
and all of the closing code keep
their existing settings.

The new mask is seven. The vector
at the start of each of four
slices takes the shared value.
The seven following groups use
the same constant as an immediate.
All 128 words get 0x002a8000.
I compared masks three and 31
on the same two groups as well.

## Measurements at compile time

I saw one LDS.128 into registers
24 to 27 per visit in the two
narrow groups in every build,
including the original mask of
one. The change is in how far
the dependency reaches.

| Mask | Copies | Immediate values |
|---|---:|---:|
| 1 | 60 | 64 |
| 3 | 28 | 96 |
| 7 | 12 | 112 |
| 31 | 0 | 124 |

For seven, that single load moved
64 instruction slots earlier in
the middle group and 63 earlier
on the side. The compiler can
start it as soon as the first
four registers become free. The
disassembly does not establish
how many cycles it saves.

On CUDA 13.4.92 each alternative
matches 62 of 64 kernels in PR
1510. The middle stays at 159
registers and 1768 slots. The
side stays at 168 and 8248. For
the mask of seven I found 377
different raw instruction words
in the middle between slots
1267 and 1676. All 337 changed
slots on the side lie between
3574 and 3984. Nothing spills.
The 1158 matrix instructions
remain plain. All 1936 conversion
multiplies have opposite input
parity.

## Verification

I extracted the template choices,
loop and conversion into a host
test with address and undefined
behavior sanitizers. It checks
16 compile time combinations of
compiler, shape, role and input
source. I checked the actual
arithmetic against a separate
unsigned reference, including
the bias word order for each of
four lanes. I counted the writes
to every reset word and checked
which source supplied it. The
tests covered 41184 loop visits,
180224 input cases and 23068672
output words per build. All 12
injected changes failed in each
of five versions including the
middle and side changes alone.

I traced both changed kernels
from the branch around the eight
persistent bias pairs to the
branch to the next visit. The
check follows the register of
each input and result through
32 bias loads, 128 products and
96 byte permutations. It checks
the store addresses and all 32
packed words, all 128 resets and
the survival of the eight pairs.
For each of four settings and
two kernels the test rejected
402 instruction removals.
The input test matched 9216
transfers and caught 17 faults.
CUDA 12.8.93 matches the control
in all 64 kernel bodies.

## Decision

Compare the five rates and the
last three against both controls.
Changing a shared source in the
C++ does not imply less shared
traffic in the executable.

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
