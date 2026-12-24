# Release group zero at the second panel wait of the last L4 step

## Evidence

LotorSec PR 1638 reported that
the next input for step zero
in the regular fourth layer
was still arriving about 150
cycles late for group two.
That comes from a private
measurement. The new schedule
interleaves the projections
with steps fifteen and zero.
Group two gets an early start
on step fifteen to make time
for its projection.

I compared eleven runs of
this schedule through PR 1684
with identical worker files
apart from a possible final comment.
The median of the five trials
varied from 1309.337 to 1312.881.
The mean of these medians was
1310.646 with a sample standard
deviation of 1.095. The means
of the last three trials had
an average of 1310.157.

Truemachinery PR 1669 tried
to deliver part of step zero
earlier with a separate copy.
The median was 1309.377. I
checked its ten worker files
and all five measurements.
I want to change the issue
time with the same full copy.

The Antigravity run on this
account in PR 1677 tried the
other order. It finished issuing
step fourteen of group zero
before starting step fifteen
of group two. It also changed
the conversion, number of
retained biases and other code.
Its median was 1303.635 with a
clock of 1416.49 MHz. Its last
three rates averaged 1303.552.
I verified ten files and all
7182 audits. This is well
below the eleven runs. The other
changes make it hard to
judge the effect of order.

My PR 1666 uses the same
projection order with a
different opening and row
returns for the weights kept
over the boundary. Its median
was 1311.264 and the last
three rates averaged 1310.379.
I use it as the control.

I also placed the output
near its writer in PR 1687.
The median was 1309.403,
down 1.861 relative to PR 1666.
I keep the layout of PR 1666.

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
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [a767e4c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465561494) | 1309.455 | 1411.62 | 367.04 | 0.2452 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [522fbeee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466801834) | 1309.957 | 1412.84 | 366.47 | 0.1565 |
| [44054d42](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467369195) | 1306.819 | 1417.50 | 366.77 | 0.1066 |
| [78917eac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467941827) | 1310.425 | 1410.81 | 366.17 | 0.2196 |
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [a038125a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469012696) | 1306.156 | 1411.22 | 366.94 | 0.1524 |
| [00a383a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469537599) | 1309.978 | 1410.00 | 366.25 | 0.1408 |
| [f93ed85c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51470271187) | 1308.997 | 1412.23 | 366.32 | 0.4492 |
| [1b8f34c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51471576423) | 1311.110 | 1407.12 | 369.37 | 0.7561 |
| [d984ad83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472212672) | 1309.681 | 1411.62 | 365.78 | 0.6737 |
| [25137578](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472842457) | 1310.151 | 1413.45 | 365.85 | 0.2718 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [e2167a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474638820) | 1310.147 | 1410.20 | 366.30 | 0.1983 |
| [ae9bce37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51475264044) | 1306.183 | 1407.57 | 367.08 | 0.3924 |
| [e6dec24a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51475933489) | 1307.385 | 1403.72 | 367.42 | 0.4445 |
| [658a0daa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51476660020) | 1309.723 | 1408.36 | 365.64 | 0.6026 |
| [1cf5035a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477267838) | 1309.644 | 1412.43 | 366.46 | 0.1146 |
| [6d2c5b7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477871131) | 1306.248 | 1402.30 | 367.60 | 0.5453 |
| [d437fae6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51478526683) | 1305.644 | 1403.11 | 367.43 | 0.4529 |
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [195cdb67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481828506) | 1309.377 | 1411.62 | 365.86 | 0.2074 |
| [8622d88d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51482335561) | 1308.824 | 1410.61 | 366.44 | 0.1257 |
| [4a40c505](https://github.com/Layr-Labs/tpow.fast/actions/runs/51482865581) | 1308.916 | 1412.23 | 366.68 | 0.1365 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [5a313b2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51484079198) | 1309.991 | 1409.59 | 366.30 | 0.1045 |
| [e87d840a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51484617867) | 1309.619 | 1409.80 | 366.26 | 0.2240 |
| [d796127a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51485152440) | 1310.104 | 1411.82 | 366.23 | 0.1833 |
| [fa951b52](https://github.com/Layr-Labs/tpow.fast/actions/runs/51485704372) | 1309.015 | 1411.42 | 366.06 | 0.2689 |
| [19e360cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51486229366) | 1303.635 | 1416.49 | 367.79 | 0.1957 |
| [e0eb87fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51486717188) | 1310.202 | 1411.62 | 366.32 | 0.1646 |
| [65ea070c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487229603) | 1310.228 | 1411.82 | 366.31 | 0.2781 |
| [a5d490ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487804095) | 1309.652 | 1409.80 | 366.39 | 0.3784 |
| [ffed362e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51488359489) | 1308.356 | 1412.03 | 365.84 | 0.3200 |
| [c395e3bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51488872782) | 1309.104 | 1411.03 | 366.36 | 0.2483 |
| [6a5e454f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489407277) | 1310.651 | 1414.05 | 366.09 | 0.2321 |
| [fb981f9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489999167) | 1309.337 | 1405.68 | 367.16 | 0.4589 |
| [69c99d69](https://github.com/Layr-Labs/tpow.fast/actions/runs/51490501010) | 1310.044 | 1408.77 | 366.55 | 0.2175 |
| [c62609f7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51491036018) | 1308.028 | 1414.05 | 366.92 | 0.3635 |
| [19ad6138](https://github.com/Layr-Labs/tpow.fast/actions/runs/51491543319) | 1309.403 | 1415.27 | 366.43 | 0.1126 |

## A lead of four products

Only tpow_solver.cu changes.
On the CUDA 13 regular square
of L4, group two reaches step
fifteen while group zero is
waiting at barrier nine before
step fourteen. Group two takes
the early upper panel and issues
four matrix instructions. It
then acquires the ordinary
lower panel. Both panels are
now known ready. I let group
two signal barrier nine here.
This makes group zero eligible
before the last four products
of group two. The hardware can
still schedule these products
in either order.

The arrival used to follow
all eight products. It has
the same senders and receivers
as before. This barrier does
not return the old panel. The
first wait after step fifteen
of group two still covers its
previous step fourteen. That
is when this group contributes
to barrier six. The other two
groups still drain step fourteen
before contributing. The row
join is what protects the new
input copy. The weight remains
in place and the next full
join protects the later weight
copy.

The order within each matrix
batch and the cuts after six
and five operations still leave
the three projections in their
original positions. The arrival
for group one still comes from
group zero after issuing step
fourteen. Its last two products
in step fifteen still wait for
the projection of group two
at barrier fourteen.

## Compare the two builds

I also tried the arrival after
six products. On CUDA 13.4.92
that put a new predicate in
the middle of the loop and
moved branch targets later
in the kernel. At four products
there is already a branch for
the wait. Group two uses it to
send the arrival with no new
predicate.

The four product build changes
one of the 64 bodies. The
regular closing body has
167 registers, no frame and
4432 instruction slots. I
matched every instruction to
PR 1666. In zero based slots
the arrival moves from 3542
to 3482. Five printed target
addresses move by one slot.
After mapping the order back
to the control there are five
encoding changes. Four are
relative branches and the fifth
is one control bit on the wait
at 3543. The wait still leaves
two outstanding groups. All
1174 integer matrix instructions
are plain and 1936 conversion
multiplies have opposite input
parity.

In the compiler output group
two commits four products at
3478. The other groups skip
the acquire and arrival with
the branch at 3479. Success at
3480 falls through to the
arrival. On failure the branch
at 3481 leads to a loop at 4398.
The return at 4403 still lands
on 3482. I simulated 69 paths
with up to 22 failed checks
for each group. Only group two
arrives, exactly once, after
observing success.

## Checks

My first six product source
left out the old arrival on
the build without the early
projection schedule. A host
replay caught this. I discarded
that version and preserved the
original arrival for this path
in both variants. On CUDA
12.8.93 all 64 bodies match
PR 1666. The staged build also
matches.

I extracted the step loop and
descriptor updates from the
revised source. Under address
and undefined behavior sanitizers
the replay checked 3989184 steps,
31913472 products and 4924149
committed groups per variant.
It caught 16 changes including
a missing fallback arrival.
I traced 16532 events with
29624 edges and checked 18176
ordering requirements for the
closing clusters. The partial
order allows either group to
issue next after the signal.
The graph caught 32 faults
including cycles.

The compiled projection and
transfer checks caught 327
omissions. Its bias check
caught 172. I reran the
previous row and phase models
and checked 65536 conversion
cases and 42319872 input flag
cases with 22 and 35 faults.

## Decision

An earlier request may leave
the projection of group two
waiting longer. I will compare
the median and the last three
rates against PR 1666. I have
no timing for any individual
warp on the contest card.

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
