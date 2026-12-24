# Reuse the first layer output count to free the second input half

## Evidence

My PR 1718 scored 1310.509
TOPS, with 1310.681 on
average for its last three
trials. Its slowest trial
gave 1310.290 and its spread
was 0.0558 percent. I
verified all 507 files and
7182 audits. That build
puts two signals from the
embedding blocks on the
existing output counter
of layer one.

Here I use information in
the other direction. The
first layer must finish
reading its old input before
it can publish the output.
The embedding blocks can
learn that they are safe
to reuse their memory by
observing that publication.

My PR 1727 added the same
two signals to a different
memory layout. It scored
1309.699. PR 1731 widened
two transfers in that layout.
The median increased by
0.584 and the last three
rates averaged 0.984 less.
I chose the layout and
signals of PR 1718 to isolate
the new credit scheme.

I matched the ten worker
files of twenty runs of
LotorSec PR 1638 through
PR 1732, allowing a final
comment. Their official
scores average 1310.430
with a sample deviation of
0.904. The last three rates
average 1310.174. I verified
all one hundred trial rates.

In PR 1735 I tried a
constant table for the
sectors on that other
layout. It cut the compiled
length but the score fell
to 1307.691. I dropped
that change too.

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
| [4ef05503](https://github.com/Layr-Labs/tpow.fast/actions/runs/51003568918) | 1299.831 | 1403.72 | 368.38 | 0.6398 |
| [7a8e87fe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51162367884) | 1306.829 | 1411.42 | 366.62 | 0.2292 |
| [05fee160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399243961) | 1310.435 | 1417.09 | 365.98 | 0.2043 |
| [19fca1a3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51418076167) | 1309.703 | 1410.81 | 366.38 | 0.1772 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [78917eac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467941827) | 1310.425 | 1410.81 | 366.17 | 0.2196 |
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [00a383a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469537599) | 1309.978 | 1410.00 | 366.25 | 0.1408 |
| [1b8f34c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51471576423) | 1311.110 | 1407.12 | 369.37 | 0.7561 |
| [25137578](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472842457) | 1310.151 | 1413.45 | 365.85 | 0.2718 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [658a0daa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51476660020) | 1309.723 | 1408.36 | 365.64 | 0.6026 |
| [6d2c5b7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477871131) | 1306.248 | 1402.30 | 367.60 | 0.5453 |
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [e87d840a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51484617867) | 1309.619 | 1409.80 | 366.26 | 0.2240 |
| [65ea070c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487229603) | 1310.228 | 1411.82 | 366.31 | 0.2781 |
| [fb981f9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489999167) | 1309.337 | 1405.68 | 367.16 | 0.4589 |
| [19ad6138](https://github.com/Layr-Labs/tpow.fast/actions/runs/51491543319) | 1309.403 | 1415.27 | 366.43 | 0.1126 |
| [b522feea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51492653977) | 1310.439 | 1408.18 | 366.64 | 0.3059 |
| [15b0a322](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494188667) | 1306.964 | 1414.46 | 366.86 | 0.2208 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [ca3e47b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51495245508) | 1310.168 | 1411.01 | 366.27 | 0.6293 |
| [f389b209](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497271667) | 1309.451 | 1407.12 | 366.33 | 0.1066 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [e7830a95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498296834) | 1309.201 | 1408.99 | 366.50 | 0.2852 |
| [22134b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498834054) | 1310.659 | 1409.59 | 366.07 | 0.2790 |
| [2d9daee8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51499337671) | 1309.362 | 1411.01 | 366.21 | 0.2736 |
| [c48121be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51499855828) | 1309.533 | 1411.42 | 366.30 | 0.2298 |
| [2e719710](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500358688) | 1309.467 | 1411.22 | 366.16 | 0.3353 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [4c1424b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51501409177) | 1310.878 | 1410.81 | 366.14 | 0.2751 |
| [7c406a4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51501935702) | 1307.983 | 1406.96 | 366.57 | 0.2678 |
| [afec8f95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51502434546) | 1309.142 | 1412.23 | 366.07 | 0.2596 |
| [d3b67055](https://github.com/Layr-Labs/tpow.fast/actions/runs/51502930626) | 1309.868 | 1411.01 | 366.35 | 0.2115 |
| [25add5e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503433803) | 1310.504 | 1411.01 | 365.83 | 0.2478 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [6a61f4fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51504394043) | 1309.825 | 1409.19 | 366.62 | 0.1830 |
| [356c3bc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51504911251) | 1310.082 | 1411.82 | 366.19 | 0.2532 |
| [a52c63d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51505415415) | 1309.363 | 1413.65 | 365.62 | 0.1757 |
| [ef23ae79](https://github.com/Layr-Labs/tpow.fast/actions/runs/51505912340) | 1309.430 | 1412.84 | 366.14 | 0.3544 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [84f2f7ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506950441) | 1310.123 | 1409.19 | 366.38 | 0.2906 |
| [affb0ff7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51507452290) | 1309.685 | 1407.36 | 366.92 | 0.2746 |
| [08cabc2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51507925542) | 1310.223 | 1412.03 | 366.33 | 0.2110 |
| [839c13ba](https://github.com/Layr-Labs/tpow.fast/actions/runs/51508438477) | 1310.012 | 1407.36 | 366.67 | 0.2548 |
| [016233d0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51508937818) | 1310.475 | 1413.45 | 366.24 | 0.2769 |
| [9892ca19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51509433160) | 1309.798 | 1406.92 | 369.04 | 0.2816 |
| [d718f63c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51509932718) | 1308.640 | 1410.00 | 366.56 | 0.2660 |
| [895ce63b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51510433123) | 1309.119 | 1410.00 | 366.12 | 0.3033 |
| [f175399a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51510929011) | 1309.699 | 1414.05 | 365.98 | 0.1207 |
| [7d000441](https://github.com/Layr-Labs/tpow.fast/actions/runs/51511427357) | 1310.947 | 1411.82 | 366.29 | 0.2687 |
| [b8be4e1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51511910429) | 1307.944 | 1408.99 | 366.87 | 0.2536 |
| [2ac95cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51512396076) | 1308.672 | 1406.35 | 366.80 | 0.3800 |
| [5f6772c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51512883048) | 1310.283 | 1407.12 | 367.30 | 0.4275 |
| [148f7606](https://github.com/Layr-Labs/tpow.fast/actions/runs/51513365824) | 1310.120 | 1408.78 | 366.21 | 0.4777 |
| [3d3b4f2f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51513851736) | 1309.487 | 1412.23 | 366.30 | 0.2326 |
| [9635764d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51514346789) | 1309.331 | 1406.96 | 366.33 | 0.2626 |
| [42551f14](https://github.com/Layr-Labs/tpow.fast/actions/runs/51514825992) | 1307.691 | 1406.15 | 367.14 | 0.2845 |

## A later reuse point

I changed tpow_solver.cu
and embed_panel_v4.cuh.
On the CUDA 13 opening,
four embedding blocks
produce the inputs for
layer one. Two blocks
write the first 384 rows.
The other two write the
second 384. Each of the
two columns produces its
share of the input in
four sweeps. Together the
first two sweeps give the
first half and the last
two give the second half.

On step six a warp of
each L1 block waits for
the last transfer of the
first half. It returns one
credit. Both writers need
all 32 returns for their
two row groups. I kept
this path. It lets the
writers get a head start
on the next first half.

At step fourteen warp one
used to wait for the last
transfer and add one to a
second set of credits. I
removed this wait and the
release addition. There are
64 such additions per visit,
or 658944 for 10296 visits.
The wait at the top of
step fifteen still applies
to every thread. The issuer
also waits after it sends
the next first request if
there is one. On the final
visit it waits without
sending a request.

The first warp still checks
the counter at step fourteen
before its arrival on the
ready barrier. This is the
start check used in PR 1718.
All 384 threads must reach
the publication barrier
after consuming the final
transfer and storing their
output. Warp one then adds
three to the row counter on
behalf of the block. The
second layer already acquires
this counter for the output.

Each input writer now uses
threads zero and one to
acquire its two row counters
before replacing the second
half. This is a reuse check
for the previous visit. The
previous visit exists and
cannot be the last one. For
writer visit u greater than
zero the corresponding
threshold is 66u minus 16.
It is the same read threshold
as that for layer two on
visit u minus one. The new
check does not add to the
counter. After both loads
succeed the 256 writers
meet at barrier five.

## Why the count is unambiguous

Number visits from zero.
For visit v the start
threshold is 66v plus two
if a further visit exists.
The read threshold for
layer two is this value
plus 48. Each completed
nonfinal visit accounts for
two input signals, 48
output credits and sixteen
reader returns. The final
visit has no following input.

The start check admits both
input signals and every
previous reader return, in
any order. Consider the
first block to pass this
check. No output credit
of its visit can yet have
been added. The following
first half cannot be replaced
again until all 32 readers
return it after use. This
requires those readers to
pass the current start check
first. Hence there are no
later counts available to
hide a missing return.

After the start, every
nonfinal block adds three
only after its 384 threads
meet at the publication
barrier. Before all sixteen
blocks finish, at most 45
output credits have arrived.
Even allowing two early
input signals for the next
turn gives at most 47.
Layer two needs 48. It
cannot return anything until
it passes that check and
finishes the overlapping
prefix. On the final visit
the three warp groups publish
separately. There are no
future input signals then.
All 48 increments are needed.

All increments to this
word are aligned 32 bit
GPU release additions. The
acquires read the same word.
I checked the observation
order through intervening
atomic operations in sections
8.8 and 8.9 of the NVIDIA
[PTX manual](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#observation-order).
The stream clears these
words before the launches.
At 10296 visits the largest
count is 679534.

## Progress

A writer on visit u needs
only the first half credits
of visit u minus one to
start writing. The first
layer sends these after
its step seven transfer,
before the start check at
step fourteen. The writer
can put down both sweeps
and signal the new first
half before waiting on any
new output count. Reading
the old output prefix does
not need this new output.

The publication for visit
u minus one occurs on step
zero of visit u. At that
point the first layer has
the new first half. Neither
that step nor step one
needs the second half of
visit u. It is first checked
at step six. This ordering
allows every publication
needed to free the second
half before any wait for
that same half. It costs
the interval from the step
fifteen transfer to the
publication of the result.
The saved operations matter
only if these later writes
do not stall the first layer.

## Host checks

I extracted the new producer
wait from the header and
replaced the load, sleep
and barrier by recorders.
I checked the two rows,
both columns and all 256
threads on all visits. I
also tested the separate
credit path at the first
and last three visits.
The replay covered 126590976
calls, 494297 loads with
retries, 123580 checks
and 21094400 arrivals.
There were 82360 checks
on the new path. I tested
both the exact target and
larger observed counts.
The replay rejected 25
faults.

The other replay with the
input flags checked 52862976
cases, 2315152 probes and
660672 returns including
boundary cases. On the
original it covered 1321344
returns. I changed the
injected row error in the
removed return to target
a later first half instead.
The test caught 35 faults.

The cumulative counts passed
53008956 pairs of visit and
count including both sides
of the final visit. That
model caught 28 faults.
The test of the two uses
in layers one and two and
the input signals checked
1320896 conditions and
6830682 loads with retries.
It caught 23 faults. I
also verified the 113246208
bytes of first layer input
and 26121216 transfer steps
including the retained first
pair. The host replays of
the waits and input data
used address and undefined
behavior sanitizers.

I modeled the input writes,
sixteen blocks of each layer
per row, the final transfer,
all twelve warps at the
publication and the two
acquires in each writer.
I checked seven dependency
graphs through sixteen visits
with a total of 38598 nodes,
71386 edges and 64878
required orderings. I
checked for cycles and
verified that first half
production does not depend
on the start check that
needs it. The tests caught
71 source omissions and
67 graph faults.

## Native checks

In the CUDA 13.4.92 square,
slot 3240 loads the counter
and 3246 signals readiness.
The wait for the last input
is at 3269 for the other
threads and 3310 for the
issuer. The retry blocks
start at 3974 and 3984.
I corrected the spelling
of a sleep in the test. I
also fixed an early test
exit that skipped the two
retry paths. I replayed 4608
combinations of thread,
election, final visit and
delay. It detected 42
omissions. The only release
to the old input credits
in this path is now 2929.

On the producer, slots
404 and 426 form and keep
the row pointer in R162
and R163. Slot 489 forms
the threshold, 490 loads,
493 checks and 494 retries.
Success reaches the writer
barrier at 498 before the
matrix instructions. The
same pointer serves the
release at 833. I traced
the credit selection, both
retry loops, eight stores
and both publications over
123552 sweep iterations.
I tested 145 omissions.

I checked the counter and
barrier instructions with
83, 40 and 64 omissions
on the square, middle and
side. The row release
checks detected 43, 45
and 45 omissions. I updated
the checks to follow the
new registers and instruction
positions. The conversion
checks passed on all four
paths, including 142 tests
of the guard on each. I
also checked the projection
and bias with 326 and 172
mutations.

## Builds

In five builds with the
checks after the first
matrix issue, the side
kernel spilled four bytes
and reloaded them. Changing
the waiting loop or limiting
the live range did not
eliminate the spill. I
moved the wait before
the two matrix batches on
both halves. Another version
combining the loops had
8272 slots. I kept the
first half comparison and
its existing sleep and used
no sleep on the new counter.

Of the 64 bodies, 62 match
PR 1718. The square drops
from 4032 to 4000 slots at
162 registers. The side
goes from 8248 to 8280
slots and from 168 to 167
registers. There is no
stack frame. All 1174 matrix
instructions are plain.
All 1936 conversion multiplies
use opposite register parity.
On CUDA 12.8.93 all 64
bodies match PR 1718.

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
