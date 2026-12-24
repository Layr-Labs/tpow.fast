# Convert both rows together on the three regular layer three paths

## Why isolate the third layer

I took the new conversion from
patternrecognition9-del PR 1810
and tested it on the code of my
PR 1799. I use it on the square,
middle and regular side path in
layer three on CUDA 13. I keep
my existing opening layers and
the overlap with the projection
in layer four. The channel
assignment and the new ordering
of the input from PR 1799 stay
in place.

The comparison for the incoming
code needs care. I verified the
ten code files of PR 1810
against my PR 1448. Only the
input header and the main file
differ, but that covers a set of
fourteen changes. The authors
report a gain against PR 1177 of
0.460 percent on one board and
0.360 percent on another. They
excluded two slow trials of the
control in the second test.
Their estimate of 0.244 percent
over my PR 1448 uses separate
comparisons with PR 1177. I
cannot reconstruct the private
comparisons from the individual
times.

The public scores tell a
different story. PR 1810 scored
1310.028 against 1310.756 in PR
1448. The first two trials
averaged only 1309.614. The last
three averaged 1311.131 against
1310.674, an increase of 0.457
using unrounded trials.

In isolation the reported change
for this part ranges from a loss
of 0.010 percent alongside a
layer four change to a gain of
0.048 percent in the final test.
An estimate from seven changes
drops from 0.035 to 0.009
percent when trials involving a
costly part are set aside. A
gain of 0.03 percent here would
mean about 0.4 TOPS. That is
smaller than the 0.814 sample
deviation of 33 scores of the
same PR 1638 worker. I would
compare both the median and the
later trials to PR 1799, which
had 1310.829 and 1311.740
respectively.

The table includes different
controls and measurements at
different times. The fourth run
of the PR 1745 code brought its
average down to 1311.094 with
sample deviation 0.409. The PR
1775 version with four input
checks now averages 1310.164
over nine scores, with sample
deviation 1.849. My opening path
keeps two checks. I did not
combine this test with the two
projection reads of my PR 1807.
Its median rose 0.513 while the
last three averaged 0.966 lower
than PR 1799.

The local exchanges in espitau
PR 1811 change the PR 1806
median by minus 2.387 TOPS and
the mean of the last three by
minus 0.948. My PR 1812 changed
the assignment of rows and then
tried all orders inside each
quartet. Its 1310.645 median is
down 0.184 from PR 1799. The
final three averaged 1310.630,
down 1.111. I exclude these
changes here.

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
| [873b506d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51548418063) | 1311.361 | 1416.08 | 365.65 | 0.2368 |
| [73f26f56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51549023009) | 1310.468 | 1408.18 | 369.07 | 0.1981 |
| [933cd10c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51549593222) | 1309.362 | 1411.82 | 365.85 | 0.2226 |
| [75183bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51550295296) | 1295.107 | 1417.30 | 369.32 | 0.4681 |
| [1c914590](https://github.com/Layr-Labs/tpow.fast/actions/runs/51551095925) | 1311.371 | 1411.22 | 366.08 | 0.4041 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [e727cfea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51553510706) | 1311.356 | 1415.88 | 365.57 | 0.6129 |
| [e87412ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51554131180) | 1311.342 | 1413.85 | 365.49 | 0.2426 |
| [d880d97c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51554733924) | 1310.502 | 1414.46 | 365.60 | 0.3221 |
| [7bd04a76](https://github.com/Layr-Labs/tpow.fast/actions/runs/51555418308) | 1311.896 | 1413.85 | 365.41 | 0.2478 |
| [4dc93982](https://github.com/Layr-Labs/tpow.fast/actions/runs/51555975208) | 1310.028 | 1411.85 | 366.07 | 0.2271 |
| [521635c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51556651041) | 1308.969 | 1411.62 | 366.43 | 0.1763 |
| [626e44a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51557220186) | 1310.645 | 1413.04 | 366.37 | 0.1083 |

## Two rows at once

I adapted the list in PR 1810.
The authors credit LotorSec,
including the list in 2bb6ce16.
That entry was cancelled. I use
the shared state and helpers
from the working front layer
code. I call the existing
multiply helper with the zero
dependent alternative disabled
and keep the original eight
vector addresses of this output.
I use the compile time order
checker on the layer three list.

Step fourteen forms the output
pointer every visit. On the
first visit it also reads eight
pairs of biases per thread. The
previous prefix sizes were ten,
six and two. The regular visits
use one fixed column tile with
one bias bank. Step two of the
first visit posts the only bias
transfer. Its completion
precedes the multiply on that
step. I keep all eight pairs for
subsequent visits. The side path
with a changing column stays on
the older code.

One conversion group handles
sixteen sums. It builds two
words for each of two rows. The
next group completes both
vectors and allows two stores.
The remaining twenty four pairs
of biases enter in six groups of
four. The first two groups of
four are both requested before
the first store. I use seven
scheduling markers between the
conversions, as in PR 1810.
There are no counter reads. The
reset operations for the next
tile start as soon as the
corresponding registers are
free.

## Where the wait belongs

I built a version that leaves
the wait in step zero. This
version waits once before
entering the loop if there is
any work. The next wait comes
inside the conversion after the
last output pair. There is no
such wait on the last visit. The
list still has the last three
groups of reset operations after
that point. The compiler moves a
few independent operations
across the source boundary. The
short form of the wait also
drops the explicit sleep hint.

Step zero of the first visit has
already been issued. Each
subsequent step zero is posted
in step fifteen of the preceding
visit. The first issuing warp
can now wait for it before
issuing step one. The receiver
of step zero needs only the
matching transfers of step zero.
In a regular visit after the
first the weight is already in
place from step fourteen. The
activation transfer still runs.
Eight uses of each barrier per
visit bring the phase to zero on
entry. The current issue can
wait for the preceding step
fourteen releases. The third
warp group can return that slot
after the already posted step
fifteen is ready. This does not
depend on issuing step one in
the next visit.

I checked the producer body and
everything from the final
publication onward against PR
1799. The step macro matches
after removing the early address
and prefix, switching off the
former late prefix and changing
the step zero condition. The
three release paths stay in
place. The normal publication is
still in step zero after the
previous visit. The last
publication still comes from
three groups. Per row the
sixteen writers contribute 48
and the sixteen readers
contribute 16 before reuse.

I checked the dependency order
in a two slot model with four
return phases. The third warp
group returns each even slot at
the odd step, once that step has
been issued. I modeled all
producers advancing together and
completing the necessary
transfers before the consumer
waits return. I checked the
retained panels, the ready and
free phases, the order of the
bias load and all epoch totals.
The fourteen sizes from zero
through 10296 visits exercised
343232 steps in each version.
The version with the inside wait
rejected eighteen source
changes. The other version
rejected fifteen. This tests the
order of events. It does not
show progress under all possible
device schedules.

## Check the data

I extracted the new conversion
from each of four variants into
C++20 with substitutes for the
device operations. I modeled the
shared reads and the vector
stores and used the actual
address expression and wire
layout header. I compared the
result to a separate scalar
formula for every output
position. I checked both sides
of the output ring, four row
groups, sixteen column tiles and
all 384 threads. I checked that
the region outside the active
panels was untouched.

Each build checked 294912 calls
and 37748736 output bytes. With
eight pairs retained there were
7077888 shared reads of pairs
and 2359296 stores of sixteen
bytes. I checked all 128 initial
values for the next tile, that
each bias pair was available and
that each output store happened
once. Address and undefined
behavior sanitizers were
enabled. Each build caught 32
deliberate changes to the reset
values or the output bytes.

I separately read the device
instructions of the two eight
pair variants with reuse. For
each of the three paths I
tracked the bias offsets, the
128 results after the last
tensor wait, the sources of the
integer multiplies, the two
stages of byte permutation and
the registers of each output
vector. Every multiply used
opposite parity for its two
register inputs. All 128
registers carried the original
start value back to the loop.

I replaced the tracked
instructions one at a time with
a no operation and reran the
checker. It detected 400 changes
in the square, 400 in the middle
and 398 in the side for each
variant. This is a check of the
conversion data flow along the
load path. It does not execute
the generated code or test the
timing of the remote transfers.

## CUDA 13.4.92

Of the 68 kernels from PR 1799,
65 match down to the instruction
bytes. Only the three with the
changed third layer code differ.
All 68 report zero stack and
local bytes. The table shows
registers and instruction slots
including padding for the whole
kernel. The last two columns
compare the wait placements for
the paired conversion.

| Path | PR 1799 | Original wait | Inside wait |
|---|---:|---:|---:|
| Square | 167 / 4448 | 167 / 4456 | 167 / 4408 |
| Middle | 155 / 2240 | 162 / 2248 | 166 / 2256 |
| Side | 163 / 5512 | 164 / 5520 | 166 / 5528 |

The middle and side both use
more registers. Reloading all
eight pairs on every visit would
cut both counts, to 162 and 163
respectively, but increase the
square to 168. I keep reuse to
reduce shared traffic. I have no
timing for any of the private
variants. I chose the variant
with the wait inside the
conversion to test the placement
reported in PR 1810.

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
