# Return each input half from warp four after its normal wait

## Why use the middle group

In my PR 1781 warp one of the
first layer sends two releases
per visit. On step six it waits
on the next transfer and returns
the first half of the input
tile. On step fourteen it waits
on the last transfer and returns
the second half. Each of these
checks repeats work already done
in the ordinary sequence of
stage waits. The extra check
also sits in the warpgroup
responsible for future
transfers.

I read espitau PR 1798. It sends
from warp eight immediately
after the normal wait in steps
seven and fifteen. That avoids
both extra checks. The code
disables the common early output
counter of PR 1794, so I
compared it with PR 1780. There
are differences in the worker
and schedule and in three
additional test headers. I
verified all 28 non-memory files
for each version.

Their result is a warning.
Against PR 1780 the median fell
by 3.457 TOPS. The final three
averaged 3.135 lower. PR 1794
also lost 4.574 in median. I
tried an early threshold on the
counter of my PR 1718 in a
separate build. I left it out
here to isolate the return path.

My hypothesis is that a release
in warp eight before the final
matrix group can delay both of
the last two groups. That warp
is in the third group, which has
to issue before the middle one
can start the last multiply. I
put the return into the middle
group itself and use different
timing on the two halves. The
intent is to spend time that
would otherwise be occupied
waiting for other work. Issuing
the release could still delay a
critical instruction or slow the
input producer. I will check
both the median and the later
trials.

The comparison is PR 1781, at
1311.163 TOPS and 1311.196 over
the last three trials. In PR
1791 I changed the spacing of
the final stores. The median
rose but the final three went
down. I use the original
spacing. Through PR 1796 the 33
repeats including LotorSec PR
1638 have mean score 1310.242
and sample deviation 0.814. The
six runs with four checks
including LotorSec PR 1775
through PR 1797 have mean
1309.422 and sample deviation
1.739.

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
| [bdb56da8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51525510823) | 1309.792 | 1412.84 | 366.20 | 0.1075 |
| [cd6d289c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536278411) | 1310.666 | 1410.61 | 366.17 | 0.1252 |
| [aa07d8a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536823217) | 1311.027 | 1410.00 | 366.14 | 0.2509 |
| [678e1b58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537411198) | 1310.834 | 1413.24 | 365.99 | 0.2819 |
| [8c6a1e6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537941778) | 1311.163 | 1418.51 | 365.93 | 0.3038 |
| [769b4aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538465273) | 1310.103 | 1410.41 | 366.15 | 0.3037 |
| [aac7c248](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538982966) | 1310.841 | 1411.42 | 366.21 | 0.2990 |
| [83d1edf5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51539506131) | 1309.824 | 1410.41 | 365.37 | 0.2877 |
| [8fe5e672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540026629) | 1309.093 | 1412.43 | 366.28 | 0.1332 |
| [fbbb3f17](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540564915) | 1310.394 | 1410.00 | 366.46 | 0.2642 |
| [77cac156](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541091554) | 1310.164 | 1409.80 | 366.30 | 0.2240 |
| [e76bbd0d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541641061) | 1310.864 | 1412.64 | 366.45 | 0.2137 |
| [4c3ff602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542208066) | 1308.395 | 1414.66 | 366.23 | 0.3244 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [e24f3cbc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543901068) | 1310.326 | 1406.35 | 366.44 | 0.3391 |
| [9b045217](https://github.com/Layr-Labs/tpow.fast/actions/runs/51544457690) | 1309.041 | 1405.95 | 366.66 | 0.3391 |
| [8752d195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545027862) | 1306.260 | 1404.32 | 367.38 | 0.4552 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [377a5f9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51546200740) | 1311.179 | 1413.65 | 366.01 | 0.1742 |
| [0228caf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51546751986) | 1309.540 | 1410.61 | 366.23 | 0.2863 |
| [96a826d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51547304468) | 1307.377 | 1414.66 | 366.46 | 0.0879 |
| [efc966a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51547846810) | 1310.829 | 1414.66 | 365.75 | 0.3596 |

## A return is for shared input space

The two stages alternate between
addresses. Each address
alternates phase on its own
cycle. At steps seven and
fifteen the stage index and
phase are both one. All lanes of
warp four have performed their
normal wait by then. That
includes all earlier transfers
of the corresponding half. The
final stage also needs the extra
arrival by the issuer. Its
opening wait still covers
earlier readers and both input
writers for the next visit when
there is one.

Returning a credit permits reuse
of the global input, which the
transfers have finished reading.
It does not release the shared
tile. The matrix group can
continue using it until the
separate return protocol
releases that stage.

At step seven I let the
warpgroup submit all eight
instructions and commit them.
The elected lane then adds one
to the return counter. At step
fifteen I return immediately
after the ready wait before the
middle group waits on barrier
four. The third group signals
this barrier after issuing the
final matrix work. The idea is
to overlap the first release
with computation and the second
with the delay between groups.

Each word belongs to one pair of
rows and one half. For visit i
the offsets are four times i
plus the row pair for the first
half, and two more for the
second half. Each row has
sixteen readers and each reader
elects one lane in one warp.
Both producers see the same sum
of 32 before reusing a half. The
two additional waits on steps
six and fourteen are disabled
only for the square first layer
in the combined opening.

## Replay of the handoff

The model extracts both return
sites, the ordinary stage waits,
initial issue, the flag polls
and the two publication paths.
It substitutes checked calls for
the assembly. It varies the
elected lane, the step count,
reader roles and the number of
failed polls. It tries every
lane in the dense cases and a
selected set of lanes for every
visit through 10296. There are
exactly 32 returns per word for
the two rows in a pair. With no
visits the reader never loads
the first input.

I checked 52862976 combinations,
including 10598272 issues of a
transfer, 662208 input flags,
2315152 vector probes and
1321344 returns. The test
rejected 35 mutations. A second
replay of the combined input and
output counter checked 1320896
cases and rejected 23 mutations.
Both run with address and
undefined behavior sanitizers. A
separate count test covered
53008956 pairs of visit and
length. It detected 28 faults.

I checked 82 source locations
and removed them one at a time.
The test caught every removal. I
also constructed dependency
graphs for lengths 1, 2, 3, 4,
7, 9 and 16. In one set the
returning warp can progress
independently after its wait. In
the other I let it lag behind
the next half and, for the last
transfer, behind the following
visit's first issue when
present. I checked for cycles
and required ordering in 49896
events with 89880 edges,
including each return before
reuse and all credits before a
dependent reuse. All 42 graph
faults were detected.

I repeated the output address,
cluster and phase checks. The
table model checked 1536
pointers and 253034496 reads.
The row test checked 6144 joins
and 2556896 phase decisions. Six
cluster graphs covered the issue
and return order. The three
tests caught twelve, thirteen
and fifteen faults respectively.
Host replay tests the arithmetic
and explicit dependencies. It
cannot test the actual transfer
engine.

## Code inspection

CUDA 13.4.92 changed one of 63
bodies. The square kernel went
from 3768 to 3744 instruction
slots. It still uses 164
registers and zero stack and
local memory. I counted six
fewer phase checks and six fewer
branches in the first layer path
including the retry blocks. That
does not mean six checks saved
on each visit. The numbers of
global additions, matrix
instructions and transfers
stayed fixed. The second layer
shares that body so I also
checked its generated code.

I followed the election, phase
waits, pointer arithmetic and
release order in the
instructions. The first release
is at slot 2829 after the group
commit at 2820. The final one is
at 3063 before the barrier at
3070. Across square, middle and
side kernels the counter checks
caught 226 omissions. The turn
checks caught 135, the square
address test twenty and the
projection drain test 24. I
checked the four conversion
paths including 1629 points in
the arithmetic and 568 in the
store and reset guards. All
single instruction removals in
those sets were detected. CUDA
12.8.93 leaves this change
disabled and matches all 64
original bodies including the
existing 80 stack bytes.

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
