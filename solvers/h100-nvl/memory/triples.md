# Three 192-row inputs and sixteen fixed columns

## Hypothesis before changes, 2026-12-18 UTC

The [hybrid](hybridpair.md) version of the middle
products did not clearly improve on two ordinary
four-by-four grids. But the [independent probes](overlap.md)
suggested that a small intermediate could help
when different groups of physical clusters move
the two weight sets. The [four-by-four](fourpair.md)
consumer needed to turn its columns. Instead try
a fixed assignment of the three receiving clusters.
Each of these clusters computes five columns of
256 for each of three 192-row inputs, plus column 15
for one of the inputs. Its sixteen ranks are five
groups of three and one extra. The three clusters
together cover all 48 positions in a single step.
They can retain 2 of 16 weight stages on every turn.

The senders use four ordinary clusters of four
rows and four columns. Each iteration has three
rows to the ring and one ordinary row to global
storage. Per fresh stage, a core consumer cluster
sends three X and six W transfers in total, or
528 KiB. This works out to 33 KiB per block versus
38 KiB in two rows of eight columns. The three
completed input strips now progress together,
with one forward and one reverse count per strip.
Try both individual 32 KiB transfers and splitting
a panel into two 16 KiB transfers to use all three
senders. Vary how the final W column is distributed.
Look for 0.5 to 1% improvement on the pair, with
special attention to the rank finishing last.

Use a 32-step first product to supply 264 rows.
The independent 20 blocks take 250 on the second
product. The three main consumers take two initial
groups of three and then 198 more groups of three
from the four producing clusters. The producers
also leave 198 direct rows. The last 25 steps take
the remaining eight rows of the prefix and all
198 direct rows. Thus the issued work covers
1,056 rows in each product. The core operation
lasts 198 producer and 200 consumer steps. Together
the three launches need at least 257 steps, one
more than two ordinary products.

Verify the coordinate mapping, exact per-slot
sources, recipients, counts and ring dependencies
on the host before running. Test only builds
without spills or WGMMA serialization.

The first four forms passed the host tests.
Each was built with inner unroll two, using
158 or 159 registers without C751 reports or
spills. Test moving the overwrite check from
step 2 to step 14 so the writer may proceed
further through its next output. Also test
publishing only once per block with an extra
barrier after stores, increasing the depth by
one or two complete groups, different K starts
and four-step unrolling. Vary the distribution
of the X senders so the 32 KiB W sender is not
also carrying a 12 KiB X payload on every
second stage. Keep the 0.5 to 1% pair goal.

The revised host test covers 490 combinations
of layouts and slot schedules. To distinguish
synchronization costs from the time between
launches, add a per-step clock and global timer
reading to three paired cases and the earlier
hybrid, using thread zero on the paired section
and its concurrent side. A change of 200 cycles
per tile would be about 0.3% over the two
products. Sample the full event independently.

The first timing sweep put trio6, trio17 and
trio5 near the top. The clock marks for trio5
also show both producers and main consumers
ahead of trio2 in cycles per tile. Check a
combination of a single publication, step-14
overwrite and the two X distributions while
leaving the actual layout and epilogue alone.
A 200-cycle gain on the paired section is
about 0.3% over the full pair.

## Schedule checks and builds

The C++ checker consumed the same launch and transfer
helpers as the paired product. It combined each of 14
distinct plans with 35 physical placements of the
seven logical clusters. Across 490 cases it checked
16,558,080 output tiles, 264,929,280 stages and
75,264,000 consumer peer relationships. For each
reader it enumerated the activation and weight
senders, covered all 4 KiB pieces exactly once and
checked that every destination returns a credit
to each source. It also checked both cache slots,
bias banks and the global ordering of publication
and return events, with the next input requested
before the current slot is returned. The dependency
graph was acyclic for all 490 plans.

Use the commands and external driver from
[residentpair.md](residentpair.md), replacing rd45
with rd46. The latter is based on rd36 with support
for clock samples from the paired section. It
compares the two full products using one common
input, two native-format weights and all bias words.
No additional packing step is needed in this test.

```
g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links46b.cpp -o links46b && ./links46b
```

All twenty paired builds were free of stack traffic
and C751 diagnostics. The first, trio0, has a depth
of two, split-W transfers, five X senders, step-2
credit check, publication per warpgroup, unroll two
and first consumer panel 16. The first three ranks
of each input send one 8 KiB piece each and two
others send 12 KiB each. W has two senders for
one panel, one for the other. The last column
loads its own weight tile. In trio1 two ranks
send 32 KiB each for W. In trio2 the spare rank
in each of the first two triples sends one W
panel to rank 15. trio3 adds that same relay
while the last three triples use the split-W
form. The remaining even/odd pairs start from
trio0 and trio2 respectively.

| Codes | Change |
|---|---|
| trio4, trio5 | Check for overwrite permission at step 14 |
| trio6, trio7 | One publication per block |
| trio8, trio9 | Three steps of intermediate storage |
| trio10, trio11 | Four steps, ordered with relay first |
| trio12, trio13 | Unroll four |
| trio14, trio15 | First consumer panel zero |
| trio16, trio17 | Four senders of 12 KiB for X |
| trio18, trio19 | Interchange X panel assignments for the eight and twelve KiB groups |

The cooperative launch used 161 registers for
trio8 and trio9, 159 for trio3, trio12 and trio13,
and 158 in the other fifteen cases. The additional
clock builds used 164 registers for trclk0 (vj4)
and 160 for trclk1..3 (trio0, trio2, trio5).

## H100 NVL results

The 310 W H100 NVL had driver 595.112.07 and
an Intel Xeon Platinum 8452Y host. The baseline
was fdb2f20 with the previous pre-READY idle
disabled for development. It passed the known
answer test. Two full-length mirror calls gave
987.0292 and 989.3733 TOPS. Median 988.201,
59.16% of peak, 0.237% spread, median 960 MHz,
308.675 W, maximum 46 °C and 1.742 CPU cores,
cap mask 0x4. The separate transfer test selected
0124563 on all ten repetitions of the 35 choices
at 48 participating ranks in the smaller group.

The event driver compared the entire 830,472,192
bytes of the second output between the ordinary
reference pairfour and all 26 other builds on
the initial input plus four fresh sets. Every
byte matched. The memcheck subset used all
27 builds on another input, checking the same
host comparison and reporting zero errors.
The following test commands ran on CUDA 13.4.92
binaries built for sm_90a.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 469802 1 48 > data
VERIFY=1 RAND=468132 timeout -k2 37 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 vj4_0124563_8_0 trio0_0124563_8_0 trio1_0124563_8_0 trio2_0124563_8_0 trio3_0124563_8_0 trio4_0124563_8_0 trio5_0124563_8_0 trio6_0124563_8_0 trio7_0124563_8_0 trio8_0124563_8_0 trio9_0124563_8_0 trio10_0124563_8_0 trio11_0124563_8_0 trio12_0124563_8_0 trio13_0124563_8_0 trio14_0124563_8_0 trio15_0124563_8_0 trio16_0124563_8_0 trio17_0124563_8_0 trio18_0124563_8_0 trio19_0124563_8_0 beclock0_0124563_8_0 trclk0_0124563_8_0 trclk1_0124563_8_0 trclk2_0124563_8_0 trclk3_0124563_8_0
VERIFY=1 RAND=466734 timeout -k2 60 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 vj4_0124563_8_0 trio0_0124563_8_0 trio1_0124563_8_0 trio2_0124563_8_0 trio3_0124563_8_0 trio4_0124563_8_0 trio5_0124563_8_0 trio6_0124563_8_0 trio7_0124563_8_0 trio8_0124563_8_0 trio9_0124563_8_0 trio10_0124563_8_0 trio11_0124563_8_0 trio12_0124563_8_0 trio13_0124563_8_0 trio14_0124563_8_0 trio15_0124563_8_0 trio16_0124563_8_0 trio17_0124563_8_0 trio18_0124563_8_0 trio19_0124563_8_0 beclock0_0124563_8_0 trclk0_0124563_8_0 trclk1_0124563_8_0 trclk2_0124563_8_0 trclk3_0124563_8_0
STAMPS=1 RAND=461982 timeout -k2 44 /workspace/scope/rd46 20 8 0 beclock0_0124563_8_0 trclk0_0124563_8_0 trclk1_0124563_8_0 trclk2_0124563_8_0 trclk3_0124563_8_0 >data
```

As in [residentpair.md](residentpair.md) these
are isolated two-product timings. Use the same
paired errors, column definitions and sampling
method for each run. They exclude the rest of
the worker and have no CPU accounting.

`RAND=461728 timeout -k3 118 /workspace/scope/rd46 18 10 0 pairfour_0124563_8_0 vj4_0124563_8_0 trio0_0124563_8_0 trio1_0124563_8_0 trio2_0124563_8_0 trio3_0124563_8_0 trio4_0124563_8_0 trio5_0124563_8_0 trio6_0124563_8_0 trio7_0124563_8_0 trio8_0124563_8_0 trio9_0124563_8_0 trio10_0124563_8_0 trio11_0124563_8_0 trio12_0124563_8_0 trio13_0124563_8_0 trio14_0124563_8_0 trio15_0124563_8_0 trio16_0124563_8_0 trio17_0124563_8_0 trio18_0124563_8_0 trio19_0124563_8_0`

332 samples, 975.0 MHz, 308.77 W, 56 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| trio6_0124563_8_0 | 989.42 | 59.23 | 3.92 | +0.479 | 0.276 |
| trio17_0124563_8_0 | 990.28 | 59.28 | 4.01 | +0.425 | 0.331 |
| trio5_0124563_8_0 | 986.97 | 59.08 | 2.29 | +0.262 | 0.181 |
| trio0_0124563_8_0 | 988.57 | 59.18 | 4.72 | +0.201 | 0.381 |
| trio12_0124563_8_0 | 986.54 | 59.06 | 4.21 | +0.182 | 0.386 |
| trio18_0124563_8_0 | 985.99 | 59.02 | 4.76 | +0.179 | 0.520 |
| trio14_0124563_8_0 | 983.81 | 58.89 | 4.23 | +0.172 | 0.382 |
| trio1_0124563_8_0 | 990.33 | 59.28 | 3.11 | +0.169 | 0.282 |
| trio3_0124563_8_0 | 986.52 | 59.06 | 3.37 | +0.161 | 0.297 |
| trio16_0124563_8_0 | 986.83 | 59.07 | 2.55 | +0.067 | 0.195 |
| trio15_0124563_8_0 | 984.88 | 58.96 | 2.74 | +0.063 | 0.163 |
| pairfour_0124563_8_0 | 986.96 | 59.08 | 2.11 | +0.000 | 0.000 |
| trio7_0124563_8_0 | 987.68 | 59.12 | 2.02 | -0.012 | 0.183 |
| trio13_0124563_8_0 | 989.00 | 59.20 | 1.92 | -0.023 | 0.197 |
| trio4_0124563_8_0 | 985.37 | 58.99 | 3.55 | -0.050 | 0.287 |
| trio19_0124563_8_0 | 982.51 | 58.82 | 2.21 | -0.076 | 0.163 |
| vj4_0124563_8_0 | 983.26 | 58.86 | 1.60 | -0.110 | 0.243 |
| trio2_0124563_8_0 | 987.59 | 59.12 | 2.27 | -0.119 | 0.196 |
| trio11_0124563_8_0 | 987.18 | 59.10 | 3.15 | -0.333 | 0.218 |
| trio10_0124563_8_0 | 982.30 | 58.80 | 2.91 | -0.405 | 0.256 |
| trio9_0124563_8_0 | 984.18 | 58.92 | 3.30 | -0.491 | 0.185 |
| trio8_0124563_8_0 | 976.82 | 58.47 | 4.59 | -0.512 | 0.387 |

### Timing samples from thread zero

The clock driver kept the first and last 8
iterations in its overall count. It calculated
a mean for each cluster, or all twenty blocks
for the side. The table gives medians over
the associated clusters and eight launches.
The first four clusters are producers (P)
for all paired builds. Two clusters are regular
consumers (M) and the third is shown alone (R)
because vj4 gives it different work. For
beclock0 the labels simply denote the same
groups. The 256 steps of beclock0 cover two
complete products. The trclk samples omit
the ordinary prefix and suffix. The timing
columns are the first and last timestamps
relative to main block zero, in milliseconds.
The other fields are cycles per pass, including
the slowest rank mean, first iteration mean,
median of individual samples and p99. The
parser splits the driver output at its literal
backslash-n separators.

```
Build Group Start End Mean Slow First Median P99
beclock0 P 0.0 13.74 49842 49843 53910 49814 50368
beclock0 M 0.0 13.754 49941 49942 54082 49909 50600
beclock0 R 0.0 13.755 49946 49946 54160 49910 50568
beclock0 S 0.001 13.755 49922 49948 54148 49893 50650
trclk0 P 0.0 10.688 51352 51353 54060 51108 53834
trclk0 M -0.0 10.641 51246 51246 53480 51394 52778
trclk0 R -0.0 10.532 51526 51526 53770 50968 54275
trclk0 S 0.001 10.509 49828 49862 55238 49791 51046
trclk1 P 0.0 10.726 51146 51148 53826 50898 53268
trclk1 M 0.0 10.784 50886 50886 53717 51060 52608
trclk1 R -0.0 10.783 50916 50918 53702 51106 52666
trclk1 S 0.001 10.568 49842 49918 54471 49812 50591
trclk2 P 0.0 10.556 51150 51152 54072 50913 53503
trclk2 M 0.0 10.613 50926 50926 53821 51061 52808
trclk2 R -0.0 10.613 50938 50938 53750 51076 52756
trclk2 S 0.0 10.4 49848 49928 54634 49815 50624
trclk3 P 0.0 10.532 50823 50826 54028 50774 53514
trclk3 M 0.0 10.59 50593 50594 53844 50408 52544
trclk3 R 0.0 10.591 50580 50580 53851 50361 52594
trclk3 S 0.0 10.447 49844 49916 54554 49818 50500
```

### Longer paired check on fresh data

`RAND=464425 timeout -k3 138 /workspace/scope/rd46 63 16 0 pairfour_0124563_8_0 trio6_0124563_8_0 trio17_0124563_8_0 trio5_0124563_8_0 trio0_0124563_8_0`

395 samples, 960.0 MHz, 308.93 W, 58 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| trio0_0124563_8_0 | 983.10 | 58.85 | 1.02 | +0.358 | 0.065 |
| trio17_0124563_8_0 | 982.28 | 58.80 | 0.99 | +0.295 | 0.053 |
| trio5_0124563_8_0 | 981.93 | 58.78 | 0.95 | +0.276 | 0.049 |
| trio6_0124563_8_0 | 981.70 | 58.77 | 1.06 | +0.270 | 0.074 |
| pairfour_0124563_8_0 | 979.30 | 58.62 | 0.77 | +0.000 | 0.000 |

The standard error on the 0.358% gain for trio0
was 0.065 percentage points, with all eight
paired observations positive. The smallest was
0.172%, largest 0.726%. trio5 and trio17 also
had eight positive pairs. The earlier preliminary
leader trio6 gained 0.270% and won seven.
These measurements also include the prefix
and the final product completion step.
The strong relative result of trio0 despite
its higher cycle counts is consistent with
the difference in sustained clock during the
paired section. There is no separate per-kernel
power measurement.

### Combining publication and credit changes

The last four variants all use 158 registers
and check overwrite at step 14. trio20 uses
one publication per block, trio21 adds the
two-panel relay, trio22 uses only the relay
and four X senders, and trio23 combines all
three changes. They use exactly the layouts
already covered by the static checker.

```
VERIFY=1 RAND=464311 timeout -k2 26 /workspace/scope/rd46 1 3 0 pairfour_0124563_8_0 trio5_0124563_8_0 trio6_0124563_8_0 trio20_0124563_8_0 trio21_0124563_8_0 trio22_0124563_8_0 trio23_0124563_8_0
VERIFY=1 RAND=46034 timeout -k2 18 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 trio5_0124563_8_0 trio6_0124563_8_0 trio20_0124563_8_0 trio21_0124563_8_0 trio22_0124563_8_0 trio23_0124563_8_0
```

`RAND=461265 timeout -k3 69 /workspace/scope/rd46 30 10 0 pairfour_0124563_8_0 trio5_0124563_8_0 trio6_0124563_8_0 trio20_0124563_8_0 trio21_0124563_8_0 trio22_0124563_8_0 trio23_0124563_8_0`

178 samples, 960.0 MHz, 308.88 W, 57 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| trio21_0124563_8_0 | 990.79 | 59.31 | 2.89 | +0.399 | 0.227 |
| trio22_0124563_8_0 | 988.16 | 59.15 | 1.69 | +0.387 | 0.158 |
| trio6_0124563_8_0 | 986.89 | 59.08 | 1.80 | +0.276 | 0.152 |
| trio20_0124563_8_0 | 988.29 | 59.16 | 2.48 | +0.241 | 0.144 |
| pairfour_0124563_8_0 | 984.73 | 58.95 | 1.51 | +0.000 | 0.000 |
| trio23_0124563_8_0 | 984.48 | 58.93 | 1.89 | -0.085 | 0.262 |
| trio5_0124563_8_0 | 985.03 | 58.97 | 2.95 | -0.141 | 0.206 |

The final four paired cases matched on the
initial and three fresh full-size results and
the extra memcheck set. Memcheck reported no
errors. The combined changes did not produce
a convincing improvement over trio0.

Verdict. Keep the three-row schedule for further
testing. The longer comparison supports a small
gain on this board, including the cost of the
two ordinary phases and the extra step. The
fastest paired section still has more than 700
cycles per tile to recover against the ordinary
kernel. Check whether a change in the handoff
can reduce that cost. Do not extrapolate a
leaderboard score from the development rates.
