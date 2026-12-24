# Place the first handoff to the projection after five multiplies

## Which comparison

I want to separate a change in
the timing of the final
projection from changes to the
order of the channels. I start
with my PR 1799. The question is
whether to leave two steps of
the matrix work or three behind
the first projection. This is
the fifth multiply setting used
by dadon in PR 1815. I retain
the existing second setting of
five. I added a compile time
check that either split is
inside the second panel.

In the earlier LotorSec PR 1638
study the regular fourth layer
determined the speed of the back
pair. The report described the
time to convert 128 results per
thread before the projection can
start. Leaving no other work to
cover that cost gave a delay on
the tensor unit. The reported
counts of lost cycles on a
private card were 319 with a
split after four multiplies, 255
with six and five, then 220
after introducing the early
quarter of the next input. The
counts for five and six, six and
six, seven and six or seven and
seven lay between 308 and 619. I
found no separate result for
five and five in that
comparison.

Dadon PR 1815 reports two tests
of this last setting. Here are
the private scores I extracted.
The controls in each row use the
code from my PR 1791. I do not
have individual times of every
arm to verify these summaries.

| Test | PR 1791 | Five and five | Difference |
|---|---:|---:|---:|
| 62 | 1272.638 | 1274.087 | +1.449 |
| 63 | 1273.466 | 1273.809 | +0.343 |
| Mean | 1273.052 | 1273.948 | +0.896 |

I use only the two matching
groups here. The reported 1.18
TOPS difference uses a lower
mean of the control. The change
to the split itself can only be
compared to the version with the
same setup. In test 62 this
reference had 1272.241, or 1.846
below the selected setting.
There are several choices in
that test. I expect the largest
change to overestimate the gain.

The official result for PR 1815
went the other way. Its 1309.793
was 1.686 below PR 1791, and its
last three averaged 1309.572,
down 1.454. That build also uses
a combined allocation, two
rounds on groups of four, the
extra order search and a
different method of matching
input paths. I retained my setup
from PR 1799 to keep this a test
of one split.

The control has a 1310.829
median and a mean of 1311.740
over the last three trials. The
33 matching workers of PR 1638
have mean 1310.242 and sample
deviation 0.814. The ten code
files of PR 1745 also match
across five submissions through
PR 1814. The median scores have
mean 1310.926 and sample
deviation 0.516. An effect of
one multiply at the edge of a
tile may be smaller than either
sample deviation.

I also tried processing the
output of the third layer in
pairs of rows and moved the wait
for the next step zero into that
conversion. PR 1819 gave
1310.243 TOPS, down 0.586. The
mean over the last three trials
was 1310.111, down 1.629. I went
back to the original conversion
and the step zero wait from PR
1799. The next comparison
changes only the split in layer
four.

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
| [ea47128a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51557781129) | 1307.517 | 1412.64 | 366.66 | 0.2245 |
| [c2821f67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51558430752) | 1310.253 | 1412.03 | 365.96 | 0.3073 |
| [70709815](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559014728) | 1309.793 | 1405.68 | 367.32 | 0.2867 |
| [b61f3e8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559641179) | 1311.002 | 1413.45 | 365.31 | 0.2513 |
| [dca52b5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51560213035) | 1310.249 | 1411.01 | 366.16 | 0.1714 |
| [aad705c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51560843431) | 1307.776 | 1415.14 | 365.98 | 0.2272 |
| [855fe217](https://github.com/Layr-Labs/tpow.fast/actions/runs/51561426562) | 1310.243 | 1413.85 | 365.55 | 0.2170 |

## The two waits

Each regular projection block
has three warp groups of 128
threads. Its final step has
eight multiplies per group. The
first four use one panel and the
second four use the other. The
middle group visits the lower
panel first. The upper and lower
order for each of the other
groups stays as in PR 1799.

I moved the extra commit within
the second panel of step
fifteen. All three groups now
commit four operations, then
one, then three. Only group one
waits for the projection of
group two between the last two
batches. Barrier fourteen still
means that all eight projection
instructions of group two have
been queued. The wait does not
require the projection to have
finished.

The other split stays in step
zero. All three groups commit
five and then three operations.
After the first visit group two
waits between those batches for
group one to queue its preceding
projection. This uses barrier
fifteen, with no wait during the
first visit and no corresponding
arrival from the last projection
of group one.

One possible benefit is that a
third multiply after the first
handoff may cover more of the
time before the next projection
is ready. The cost is one less
before it, which may force the
machine to wait earlier. In both
cases each step still computes
all eight terms in the same
order. I did not change the
setup or arithmetic.

## Which rows can be reused

The upper activation rows of
group two become the storage for
the projection weights. The
first panel of that group is the
upper one. A wait allowing two
groups of operations to remain
in flight after three commits
covers at least the first four
multiplies. That is sufficient
for those rows to be free.
Keeping the split strictly after
four and strictly before eight
preserves that fact. The same
count is important to group one
for the lower panel. It can
return its early vote once the
first four multiplies are done.
The other two groups vote after
a full wait. The next step one
still needs the early quarter
transfer and the regular ready
event where it needed them
before.

Group two can reach the first
projection without passing
either of the changed wait
positions as a waiter. It
returns credit to group zero
before requesting the projection
weights. Group one can then
finish step fifteen and issue
its projection before group two
needs to finish the next step
zero. No new arrival or barrier
number was introduced.

## Tests of the ordering

I checked the source against PR
1799 including all nine other
files. The change only spans the
declaration of the split and the
assertion. I checked the active
settings for the two panel
order, descriptor advancement,
step fifteen staggering, the
projection weight copy and the
groups used for step zero and
step fifteen.

I built a graph for the
dependencies in the three warp
groups around the two handoffs.
I modeled steps zero, fourteen
and fifteen, the projection and
the credits that gate these
steps. The other matrix work is
one node per group. The graph
assumes the required external
reader epochs and completed
transfers are available when
needed. It checks the local
order and cannot establish
forward progress under device
contention.

For each of four versions I
checked thirteen lengths,
including zero, one, two, the
boundary at eight, and both
sides of sixteen and thirty two,
and a length of 264. The
combined graphs for one version
contained 44151 events,
including 30888 multiplications
of matrices and 2133 pairings of
a sender with a waiter. I
checked the order of each panel,
the commit counts, the order of
the credit for the projection
weights and the bootstrap and
final conditions. All six
intentional faults were detected
in each version, including a
wait before the first matching
arrival, an extra dependency
cycle and a missing commit.

## Generated instructions

I built the original and the
three alternatives using CUDA
13.4.92. All have 68 kernels
with zero stack and local bytes.
In all three alternatives 67
match down to the instruction
bytes. The one difference is the
square kernel covering the last
two layers. It uses 167
registers and has 4448
instruction slots including
padding in every build.

| Split after multiply | Different encodings | Different disassembled lines |
|---|---:|---:|
| Six and five | 0 | 0 |
| Five and five | 8 | 7 |
| Seven and five | 8 | 7 |
| Six and six | 10 | 10 |

For the chosen schedule only
slots 3506 through 3513 differ,
counting from zero. The first
multiply of the second panel now
closes a group at 3506. The
barrier instruction moved from
3511 to 3508. After it there is
the next descriptor update, the
warp group fence and the three
multiplies of the last batch.
The last multiply remains at
3517. In step zero the barrier
remains at 2517 and the last
multiply at 2528.

I followed the uniform registers
of both descriptors between the
eight tensor instructions in
each step, checking both panel
orders for step fifteen.
Measured from the first multiply
of each panel, the left offsets
are 0, 2, 256, 258 and the right
offsets are 0, 512, 1024, 1536.
The two panel starts differ by
3584 in descriptor units. I also
checked the commit positions,
the barriers, the waits for
completion and the eight
projection instructions. I
replaced each of 75 instructions
individually with a no
operation. The checker caught
each change on all four builds.

The CUDA 12.8.93 build keeps the
original path. All 64
instruction bodies and the
resources match the parent
including its existing 80 stack
bytes.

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
