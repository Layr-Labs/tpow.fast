# Six stationary groups and two middle layers

## Hypothesis before editing, 2026-12-19 UTC

The 96-block approach in [frontier.md](frontier.md) failed memcheck in
some cases, and even the cases with correct checksums were more than 10%
slow. It alternated between column halves with two-row clusters. The [even
split](equalpair.md) also moved columns, with three 4 by 4 and one smaller
group per layer. Both predate the [stationary three-row
assignment](triples.md) and [20-slot buffer](rollingcolumns.md). Use three
groups of 16 on the first layer and three on the second, each fixed to one
matrix column tile per block for 256 iterations. Both use the
five-by-three arrangement with a final sixteenth rank. The six groups pass
768 rows directly in a small buffer, up from 594. The remaining 36 blocks
handle 288 independent rows. No credit exchange across grids, no ordinary
prefix or suffix. This removes two sets of full-grid launches and can
avoid one extra write and read of 130.5 MiB. Aim for 0.3 to 0.7% relative
to the retained middle pair. Risks include the first fill, the uneven side
progress and the loss of separation between the two 16 MiB sets of weights
when shifting away from the earlier arrangement of four and three
clusters.

Use three non-intersecting parts. A 16-block group processes 128 rows of
both products, 20 blocks handle the next 160 and the six cooperative
groups take the last 768. When all the descriptors from visit 15-L have
arrived the input can release the first 16-L slots. The producer waits at
its penultimate stage before reusing them. Validate both retained inputs
across each side turn. Check the dependencies from both the early return
and the next-row lookahead. Measure all twenty orders with three producer
clusters and three consumer clusters if the six groups can run
concurrently.

## Cases

All runs have 256 iterations per cooperative block and 128 per
noncooperative block per layer. Call a the 4-visit buffer with 16 and 0 as
the starting panels of the second and first products. Variants b, h, m and
n use 8, 12, 2 and 14 trailing visits. The version with 16 trailing
visits, k, is invalid because the release condition 15-L is never reached.
Caught this when reviewing the generated code. It was excluded from the
test pack and all runs. The generator and checker now require 1 to 15.
Variant c uses four activation senders, d changes column 15 forwarding, e
uses a 4 by 4 group on the first independent launch in place of 2 by 8, f
and g start the second product at 0 and 8, i swaps producers and readers,
and j waits at 12 in place of 14.

The host command `g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links59a.cpp
-o links59a && ./links59a` passed 385 cases (11 unique plans, with a and j
sharing a plan, and 35 input layouts compacted to 20). In total 13009920
tiles, 208158720 transfer stages and 151388160 peer checks. The graphs
were acyclic for both wait positions since the output wait happens before
each write and the reader returns before the next request. Modules built
using the [projection experiment](projectedpair.md) commands with CUDA
12.8.93, targeting sm_90a. All twelve modules had zero spill and zero
stack, no C7519. Register count 158 except 159 for d in the cooperative
kernel. The [static check](handoff.md) for a uniform register conflict
reported no candidates across the twelve cooperative kernels.

### Timing probes before testing on the device

A change of 200 cycles in the slowest group matters at the 0.4% level per
iteration. Compare the actual start and end times for every group,
recording the low 32 bits of clock and global nanosecond timer from one
lane at each iteration boundary. The 132 lines per grid have up to 258
pairs, with separate marks for the start and end of both 128-iteration
independent calls. Capture time and median cycles for the ordinary case,
the earlier 112-block middle pair, the new six-group assignment, its
reversed roles and the 4 by 4 independent group. Do not mix instrumented
and clean timings.

## 700 W diagnostic

With no H100 NVL in stock a higher-clock comparison used an H100 80GB HBM3
at its 700 W limit, driver 595.112.07, Xeon Platinum 8460Y+. The reference
peak in this section is 1979 TOPS. These are development results on
different hardware. First ran the unmodified fdb2f20 worker with `REPS=1
UNITS=4194304 WARM=0 GATE=55 timeout -k2 65 python3 -u
/workspace/mirror.py orig`. Two calls, median 1664.118 TOPS, 84.09% peak,
spread 0.140%, median 1642.50 MHz, 697.97 W, maximum 59 C and CPU usage
1.7400 cores, union of reason masks 0x4.

The layout probe `timeout -k3 62 /workspace/scope/weights8 10 6 595832 1
48 > data` picked 0124563 on all ten passes. The middle pair, six-group
variants and all instrumented versions matched pairfour on the initial
input and four additional inputs. Memory checking under graphs on those 19
builds reported no errors. Both graph comparisons for all twenty possible
group orders passed for the twelve uninstrumented changes. Each comparison
was of all 830472192 intermediate bytes.

```
VERIFY=1 RAND=594075 timeout -k2 37 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 troll12_0124563_8_0 six59a_0124563_8_0 six59b_0124563_8_0 six59c_0124563_8_0 six59d_0124563_8_0 six59e_0124563_8_0 six59f_0124563_8_0 six59g_0124563_8_0 six59h_0124563_8_0 six59i_0124563_8_0 six59j_0124563_8_0 six59m_0124563_8_0 six59n_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 sclk0_0124563_8_0 sclk1_0124563_8_0 sclk2_0124563_8_0
VERIFY=1 RAND=594576 timeout -k2 45 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 troll12_0124563_8_0 six59a_0124563_8_0 six59b_0124563_8_0 six59c_0124563_8_0 six59d_0124563_8_0 six59e_0124563_8_0 six59f_0124563_8_0 six59g_0124563_8_0 six59h_0124563_8_0 six59i_0124563_8_0 six59j_0124563_8_0 six59m_0124563_8_0 six59n_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 sclk0_0124563_8_0 sclk1_0124563_8_0 sclk2_0124563_8_0
args=(pairfour_0124563_8_0 troll12_0124563_8_0)
for o in 0124563 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563; do
    for i in a b c d e f g h i j m n; do args+=("six59${i}_${o}_8_0"); done
done
VERIFY=1 RAND=593726 timeout -k2 55 /workspace/scope/rd46 1 1 0 "${args[@]}"
```

### Elapsed time and cycles

`nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Xptxas=-v rd59.cu -L "$root/lib" --cudart shared -ldl -o ../bin128/rd59`

`STAMPS=1 RAND=594729 timeout -k3 48 /workspace/scope/rd59 19 6 0 beclock0_0124563_8_0 trk59_0124563_8_0 sclk0_0124563_8_0 sclk1_0124563_8_0 sclk2_0124563_8_0 >data`

Diagnostic driver with the clock markers. beclock0 covers both ordinary
grids. trk59 accounts for the cooperative part of troll12 alone. sclk0,
sclk1 and sclk2 are versions of a, i and e. In all three, group 3 is the
sixteen independent blocks and 7 the twenty others. In sclk1 groups 0
through 2 read the intermediate. Otherwise these are the producers.
Medians of six observations. Columns are build, group, block count, first
and last time in us relative to block zero, mean cycles, highest per-block
mean, first and second interior mean, first step mean, median and p99 step
cycles.

```
beclock0 0 16 0.0 8129.1 50126 50128 50071 50141 55758 50076 50915
beclock0 1 16 0.0 8129.1 50108 50110 50053 50124 55626 50060 50865
beclock0 2 16 -0.0 8129.1 50109 50110 50055 50126 55686 50062 50884
beclock0 3 16 -0.0 8139.5 50225 50226 50160 50217 56101 50173 51138
beclock0 4 16 -0.1 8157.5 50301 50302 50132 50502 55532 50222 51304
beclock0 5 16 -0.1 8157.5 50317 50318 50142 50516 55732 50242 51338
beclock0 6 16 0.0 8157.8 50428 50429 50270 50521 56278 50378 51412
beclock0 7 20 0.4 8157.6 50253 50292 50092 50411 55760 50169 51342
trk59 0 16 0.0 6487.3 53084 53088 52810 52872 55133 52828 54382
trk59 1 16 0.0 6487.3 53052 53056 52782 52828 55122 52793 54430
trk59 2 16 -0.0 6487.4 53056 53059 52782 52834 55178 52801 54604
trk59 3 16 0.0 6487.2 52980 52984 52717 52782 55070 52740 54514
trk59 4 16 -0.0 6522.1 52832 52832 52826 52886 55369 52828 54222
trk59 5 16 -0.1 6522.0 52854 52855 52850 52908 55214 52856 54276
trk59 6 16 -0.1 6522.0 52864 52864 52868 52914 55467 52856 54218
trk59 7 20 0.0 6211.9 50149 50286 50066 50158 57850 50060 51481
sclk0 0 16 0.0 8401.6 53032 53032 53436 52640 54954 52964 55130
sclk0 1 16 0.0 8401.6 52984 52984 53372 52624 54764 52916 54964
sclk0 2 16 0.0 8401.6 52988 52990 53400 52619 54700 52926 54960
sclk0 3 16 0.2 8115.2 51355 51356 51365 51314 55444 51246 53178
sclk0 4 16 -0.0 8436.0 53534 53534 53750 52840 120032 53202 55659
sclk0 5 16 -0.1 8435.9 53582 53582 53821 52867 120116 53244 55732
sclk0 6 16 0.0 8435.8 53601 53601 53882 52897 114216 53274 55778
sclk0 7 20 0.6 8034.9 50754 50864 50956 50514 56700 50630 52884
sclk1 0 16 0.0 8377.0 53164 53165 52883 52988 119894 52890 54444
sclk1 1 16 0.0 8377.5 53128 53128 52846 52955 119757 52870 54328
sclk1 2 16 -0.0 8377.1 53127 53128 52852 52949 119942 52857 54436
sclk1 3 16 0.2 8113.5 51369 51370 51399 51326 56244 51296 52824
sclk1 4 16 -0.1 8342.8 52675 52676 52596 52791 56009 52620 54395
sclk1 5 16 -0.1 8342.8 52729 52730 52648 52832 56091 52656 54418
sclk1 6 16 -0.0 8342.8 52999 53000 52948 53095 56097 52937 54792
sclk1 7 20 0.6 8010.7 50660 50786 50447 50827 57600 50568 52636
sclk2 0 16 0.0 8407.2 52830 52831 53264 52436 54809 52756 54933
sclk2 1 16 0.0 8407.3 52797 52798 53209 52448 54555 52726 54916
sclk2 2 16 -0.0 8407.2 52816 52817 53261 52437 54651 52756 54938
sclk2 3 16 0.3 8125.7 51208 51209 51286 51114 56012 51116 53158
sclk2 4 16 -0.0 8442.0 53360 53361 53596 52665 120092 53052 55559
sclk2 5 16 -0.0 8441.9 53402 53402 53645 52700 119986 53077 55658
sclk2 6 16 0.0 8441.6 53411 53412 53678 52725 114435 53078 55604
sclk2 7 20 0.6 8046.2 50642 50750 50828 50376 55948 50516 53073
```

All groups in sclk0 were active by 1 us. The second layer saw 120032
cycles in its first iteration for group 4. Its interior steps were also
longer, averaging 53750 then 52840 cycles compared with 50132 and 50502
for the corresponding group of beclock0. The independent blocks finished
early. Neither a late side launch nor just the initial handoff accounts
for the loss.

Kernel tables give median effective TOPS, percent of 1979 peak, full
spread as percent of median and mean percent change of consecutive forward
and reverse pairs relative to pairfour. SE is in percentage points. CPU
not sampled in kernel tests.

`RAND=597519 timeout -k3 130 /workspace/scope/rd46 21 16 0 pairfour_0124563_8_0 troll12_0124563_8_0 six59a_0124563_8_0 six59b_0124563_8_0 six59c_0124563_8_0 six59d_0124563_8_0 six59e_0124563_8_0 six59f_0124563_8_0 six59g_0124563_8_0 six59h_0124563_8_0 six59i_0124563_8_0 six59j_0124563_8_0 six59m_0124563_8_0 six59n_0124563_8_0`

233 samples, 1590.0 MHz, 698.53 W, 65 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1676.57 | 84.72 | 3.38 | +0.000 | 0.000 |
| troll12_0124563_8_0 | 1625.95 | 82.16 | 2.48 | -3.005 | 0.163 |
| six59h_0124563_8_0 | 1591.53 | 80.42 | 4.54 | -5.108 | 0.235 |
| six59i_0124563_8_0 | 1592.34 | 80.46 | 4.29 | -5.111 | 0.138 |
| six59b_0124563_8_0 | 1587.65 | 80.23 | 1.87 | -5.247 | 0.171 |
| six59e_0124563_8_0 | 1587.92 | 80.24 | 2.69 | -5.410 | 0.165 |
| six59d_0124563_8_0 | 1577.64 | 79.72 | 3.67 | -5.647 | 0.234 |
| six59g_0124563_8_0 | 1583.80 | 80.03 | 2.17 | -5.678 | 0.103 |
| six59n_0124563_8_0 | 1577.22 | 79.70 | 2.99 | -5.695 | 0.219 |
| six59a_0124563_8_0 | 1581.99 | 79.94 | 3.82 | -5.768 | 0.239 |
| six59c_0124563_8_0 | 1579.69 | 79.82 | 3.63 | -5.839 | 0.139 |
| six59f_0124563_8_0 | 1576.95 | 79.68 | 2.20 | -6.019 | 0.169 |
| six59m_0124563_8_0 | 1494.86 | 75.54 | 3.53 | -10.793 | 0.134 |
| six59j_0124563_8_0 | 1494.88 | 75.54 | 2.28 | -11.073 | 0.170 |

`RAND=591556 timeout -k3 101 /workspace/scope/rd46 15 10 0 pairfour_0124563_8_0 troll12_0124563_8_0 six59a_0124563_8_0 six59a_4560123_8_0 six59a_4506123_8_0 six59a_4056123_8_0 six59a_0456123_8_0 six59a_4501623_8_0 six59a_4051623_8_0 six59a_0451623_8_0 six59a_4015623_8_0 six59a_0415623_8_0 six59a_0145623_8_0 six59a_4501263_8_0 six59a_4051263_8_0 six59a_0451263_8_0 six59a_4015263_8_0 six59a_0415263_8_0 six59a_0145263_8_0 six59a_4012563_8_0 six59a_0412563_8_0 six59a_0142563_8_0`

174 samples, 1575.0 MHz, 698.80 W, 65 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1674.46 | 84.61 | 1.98 | +0.000 | 0.000 |
| troll12_0124563_8_0 | 1626.67 | 82.20 | 3.86 | -3.095 | 0.358 |
| six59a_4560123_8_0 | 1593.43 | 80.52 | 1.43 | -4.985 | 0.217 |
| six59a_4506123_8_0 | 1585.64 | 80.12 | 1.43 | -5.140 | 0.293 |
| six59a_4501623_8_0 | 1586.52 | 80.17 | 2.31 | -5.196 | 0.259 |
| six59a_0124563_8_0 | 1583.26 | 80.00 | 3.60 | -5.330 | 0.176 |
| six59a_4015623_8_0 | 1581.49 | 79.91 | 3.16 | -5.369 | 0.209 |
| six59a_4056123_8_0 | 1578.90 | 79.78 | 2.43 | -5.371 | 0.338 |
| six59a_0145623_8_0 | 1584.68 | 80.07 | 3.62 | -5.510 | 0.318 |
| six59a_0415263_8_0 | 1583.54 | 80.02 | 2.19 | -5.526 | 0.275 |
| six59a_0145263_8_0 | 1580.39 | 79.86 | 2.99 | -5.542 | 0.341 |
| six59a_4012563_8_0 | 1576.73 | 79.67 | 3.93 | -5.605 | 0.352 |
| six59a_4501263_8_0 | 1579.72 | 79.82 | 2.49 | -5.644 | 0.326 |
| six59a_0451623_8_0 | 1574.16 | 79.54 | 1.80 | -5.648 | 0.215 |
| six59a_0415623_8_0 | 1579.52 | 79.81 | 1.51 | -5.653 | 0.111 |
| six59a_4015263_8_0 | 1579.23 | 79.80 | 1.55 | -5.656 | 0.137 |
| six59a_4051263_8_0 | 1579.76 | 79.83 | 1.44 | -5.686 | 0.223 |
| six59a_0451263_8_0 | 1573.45 | 79.51 | 2.05 | -5.702 | 0.221 |
| six59a_0456123_8_0 | 1574.47 | 79.56 | 1.74 | -5.743 | 0.195 |
| six59a_0412563_8_0 | 1578.13 | 79.74 | 2.67 | -5.744 | 0.277 |
| six59a_4051623_8_0 | 1576.41 | 79.66 | 3.52 | -5.786 | 0.318 |
| six59a_0142563_8_0 | 1578.03 | 79.74 | 2.24 | -5.820 | 0.316 |

The best six-group variant in the first test lost 5.108% against ordinary
kernels. All twenty layouts for a also lost. The original buffered pair
was 3.005% slower in this test and 3.095% slower in the order comparison.
With these results it is worth a direct higher-clock test of the existing
13.4.92 three-product alternatives from [lastpair.md](lastpair.md).

### Full worker check on the SXM

`REPS=5 UNITS=1013760 WARM=0 GATE=78 timeout -k2 125 python3 -u /workspace/mirror.py mctrl50 mfixed50 p56main p56four`

The runs used the factory clock and power settings. All builds include the
usual host assist, and their full digest streams are compared for every
measured input. The table gives median effective TOPS, percent of 1979
peak, full spread, median MHz and W, maximum temperature, reason mask,
maximum cores, mean percent change of consecutive forward and reverse
pairs relative to mctrl50, SE in percentage points and pairs won.

| Job | Worker | Calls | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Cores | Delta % | SE | Won |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---|
| q59whole | mctrl50 | 10 | 1659.605 | 83.86 | 0.838 | 1623.75 | 695.52 | 65 | 0x4 | 1.6223 | +0.000 | 0.000 | 0/5 |
| q59whole | mfixed50 | 10 | 1634.960 | 82.62 | 0.776 | 1635.00 | 697.18 | 64 | 0x4 | 1.6127 | -1.384 | 0.063 | 0/5 |
| q59whole | p56main | 10 | 1635.864 | 82.66 | 1.068 | 1646.25 | 694.86 | 64 | 0x4 | 1.6186 | -1.367 | 0.087 | 0/5 |
| q59whole | p56four | 10 | 1636.602 | 82.70 | 0.974 | 1646.25 | 695.50 | 65 | 0x4 | 1.6058 | -1.427 | 0.121 | 0/5 |


Matched 10137600 units per worker on fresh requests. The buffered middle
pair lost over 1% in this high-clock comparison. The projected pair also
lost. Test the six-group case and baseline buffers at the lower clocks of
a development NVL.

## Repeat on the 310 W NVL

EPYC 9374F and H100 NVL, driver 595.112.07. First ran the original fdb2f20
worker with `REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u
/workspace/mirror.py orig`. Median of two calls 979.844 TOPS, 58.66% of
1670.5 peak, 0.478% spread. Median 971.25 MHz, 308.39 W, maximum 49 C,
mask 0x4, maximum 0.0087 cores. Repeated the initial test, scan, timing,
layout and memcheck commands above with the same binaries and arguments.
Only the references for percent of peak change, to 1670.5. The weight scan
selected 0124563 on all ten passes. The first 19-way comparison passed all
inputs.

```
beclock0 0 16 0.0 13515.9 49814 49814 49780 49822 53884 49783 50410
beclock0 1 16 0.0 13515.9 49817 49818 49788 49826 53959 49786 50407
beclock0 2 16 -0.0 13515.8 49814 49815 49778 49822 53972 49784 50408
beclock0 3 16 -0.0 13524.1 49858 49860 49813 49878 53848 49828 50468
beclock0 4 16 -0.1 13520.6 49830 49831 49836 49810 54225 49797 50527
beclock0 5 16 -0.1 13520.6 49830 49832 49837 49810 54016 49797 50454
beclock0 6 16 0.0 13525.6 49885 49886 49870 49884 54024 49850 50526
beclock0 7 20 0.5 13525.8 49828 49888 49828 49812 54351 49786 50611
trk59 0 16 0.0 10706.5 52228 52232 51966 52028 53773 51978 53286
trk59 1 16 0.0 10706.5 52244 52246 51994 52047 53678 51999 53414
trk59 2 16 -0.0 10706.7 52244 52247 51994 52046 53746 51995 53336
trk59 3 16 -0.0 10706.6 52220 52222 51956 52026 53780 51978 53298
trk59 4 16 -0.0 10763.0 51979 51980 51952 52027 53845 51952 52954
trk59 5 16 -0.1 10764.0 51998 52000 51990 52048 53884 51976 53000
trk59 6 16 0.0 10762.7 51998 51998 51996 52044 53860 51986 52810
trk59 7 20 0.1 10359.2 49782 49795 49759 49767 54746 49739 50398
sclk0 0 16 0.0 14460.8 51642 51644 51646 51622 54062 51623 52430
sclk0 1 16 0.0 14461.0 51668 51669 51672 51668 54022 51647 52614
sclk0 2 16 -0.0 14461.0 51661 51662 51672 51660 54040 51642 52597
sclk0 3 16 0.3 14147.6 50568 50568 50508 50616 54447 50512 51478
sclk0 4 16 -0.1 14521.7 51912 51912 51717 51638 112851 51644 52750
sclk0 5 16 -0.0 14521.8 51942 51944 51738 51692 112791 51690 52677
sclk0 6 16 0.1 14522.0 51936 51936 51749 51719 110556 51699 52698
sclk0 7 20 0.8 13934.7 49765 49790 49736 49770 53806 49727 50458
sclk1 0 16 0.0 14053.1 51856 51858 51608 51624 112508 51604 52616
sclk1 1 16 0.0 14053.4 51882 51883 51658 51650 112813 51636 52646
sclk1 2 16 -0.0 14053.1 51882 51882 51662 51650 112644 51623 52712
sclk1 3 16 0.2 13712.8 50584 50586 50606 50552 54874 50532 51437
sclk1 4 16 -0.0 13994.0 51421 51422 51402 51422 54206 51412 52520
sclk1 5 16 -0.0 13994.0 51438 51439 51432 51446 54273 51420 52606
sclk1 6 16 0.1 13994.0 51648 51648 51655 51650 54254 51632 52854
sclk1 7 20 0.6 13504.1 49790 49818 49750 49799 54772 49740 50684
sclk2 0 16 0.0 14011.7 51648 51650 51618 51650 54088 51627 52488
sclk2 1 16 0.0 14011.7 51652 51652 51640 51658 54058 51629 52454
sclk2 2 16 -0.0 14011.7 51648 51650 51633 51646 54080 51628 52416
sclk2 3 16 0.2 13713.2 50591 50592 50572 50593 54618 50550 51482
sclk2 4 16 -0.0 14070.6 51935 51936 51720 51674 113069 51653 52778
sclk2 5 16 -0.0 14070.6 51936 51936 51717 51668 113156 51677 52672
sclk2 6 16 0.1 14071.1 51941 51942 51718 51690 110908 51686 52570
sclk2 7 20 0.7 13498.0 49774 49794 49732 49776 54066 49730 50538
```

The gap in cycles for the main cooperative groups persists at lower clock.
Group 4 in sclk0 took 51717 then 51638 cycles against 49836 and 49810 in
beclock0. All the groups again started in the same microsecond.

`RAND=597519 timeout -k3 130 /workspace/scope/rd46 21 16 0 pairfour_0124563_8_0 troll12_0124563_8_0 six59a_0124563_8_0 six59b_0124563_8_0 six59c_0124563_8_0 six59d_0124563_8_0 six59e_0124563_8_0 six59f_0124563_8_0 six59g_0124563_8_0 six59h_0124563_8_0 six59i_0124563_8_0 six59j_0124563_8_0 six59m_0124563_8_0 six59n_0124563_8_0`

381 samples, 975.0 MHz, 308.36 W, 60 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 988.22 | 59.16 | 3.69 | +0.660 | 0.232 |
| pairfour_0124563_8_0 | 981.44 | 58.75 | 3.28 | +0.000 | 0.000 |
| six59g_0124563_8_0 | 955.62 | 57.21 | 2.84 | -2.610 | 0.161 |
| six59c_0124563_8_0 | 952.15 | 57.00 | 2.28 | -3.080 | 0.257 |
| six59a_0124563_8_0 | 952.35 | 57.01 | 3.62 | -3.174 | 0.250 |
| six59d_0124563_8_0 | 949.19 | 56.82 | 4.03 | -3.180 | 0.242 |
| six59i_0124563_8_0 | 952.42 | 57.01 | 3.57 | -3.230 | 0.208 |
| six59f_0124563_8_0 | 950.59 | 56.90 | 3.47 | -3.232 | 0.234 |
| six59b_0124563_8_0 | 947.43 | 56.72 | 2.61 | -3.482 | 0.220 |
| six59e_0124563_8_0 | 949.13 | 56.82 | 3.16 | -3.550 | 0.295 |
| six59m_0124563_8_0 | 948.34 | 56.77 | 3.02 | -3.607 | 0.219 |
| six59j_0124563_8_0 | 949.43 | 56.84 | 3.40 | -3.608 | 0.202 |
| six59h_0124563_8_0 | 945.81 | 56.62 | 3.14 | -3.867 | 0.246 |
| six59n_0124563_8_0 | 943.80 | 56.50 | 1.82 | -3.952 | 0.201 |

`RAND=591556 timeout -k3 101 /workspace/scope/rd46 15 10 0 pairfour_0124563_8_0 troll12_0124563_8_0 six59a_0124563_8_0 six59a_4560123_8_0 six59a_4506123_8_0 six59a_4056123_8_0 six59a_0456123_8_0 six59a_4501623_8_0 six59a_4051623_8_0 six59a_0451623_8_0 six59a_4015623_8_0 six59a_0415623_8_0 six59a_0145623_8_0 six59a_4501263_8_0 six59a_4051263_8_0 six59a_0451263_8_0 six59a_4015263_8_0 six59a_0415263_8_0 six59a_0145263_8_0 six59a_4012563_8_0 six59a_0412563_8_0 six59a_0142563_8_0`

285 samples, 975.0 MHz, 308.43 W, 62 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 1004.51 | 60.13 | 1.57 | +1.115 | 0.185 |
| pairfour_0124563_8_0 | 992.00 | 59.38 | 0.78 | +0.000 | 0.000 |
| six59a_0124563_8_0 | 963.80 | 57.70 | 1.99 | -2.812 | 0.235 |
| six59a_4560123_8_0 | 961.65 | 57.57 | 1.86 | -3.051 | 0.162 |
| six59a_0451623_8_0 | 958.49 | 57.38 | 1.44 | -3.448 | 0.153 |
| six59a_0145263_8_0 | 955.63 | 57.21 | 1.00 | -3.622 | 0.094 |
| six59a_4501263_8_0 | 953.92 | 57.10 | 1.81 | -3.626 | 0.268 |
| six59a_4056123_8_0 | 955.86 | 57.22 | 0.80 | -3.631 | 0.137 |
| six59a_0451263_8_0 | 953.05 | 57.05 | 1.83 | -3.662 | 0.300 |
| six59a_0145623_8_0 | 955.18 | 57.18 | 0.55 | -3.673 | 0.062 |
| six59a_4012563_8_0 | 952.63 | 57.03 | 1.16 | -3.686 | 0.206 |
| six59a_0415623_8_0 | 954.70 | 57.15 | 0.84 | -3.690 | 0.085 |
| six59a_4501623_8_0 | 954.03 | 57.11 | 1.00 | -3.705 | 0.138 |
| six59a_4506123_8_0 | 954.33 | 57.13 | 0.67 | -3.731 | 0.077 |
| six59a_0456123_8_0 | 954.18 | 57.12 | 1.29 | -3.734 | 0.116 |
| six59a_0415263_8_0 | 952.83 | 57.04 | 1.18 | -3.747 | 0.164 |
| six59a_0412563_8_0 | 953.81 | 57.10 | 0.85 | -3.756 | 0.144 |
| six59a_4015263_8_0 | 952.78 | 57.04 | 0.82 | -3.788 | 0.123 |
| six59a_4015623_8_0 | 954.17 | 57.12 | 0.70 | -3.817 | 0.064 |
| six59a_4051623_8_0 | 954.13 | 57.12 | 0.93 | -3.826 | 0.086 |
| six59a_0142563_8_0 | 952.60 | 57.02 | 0.54 | -3.925 | 0.070 |
| six59a_4051263_8_0 | 951.43 | 56.95 | 0.82 | -3.938 | 0.118 |

Memcheck reported no errors and the 242-way output test passed on both
inputs. In the first uninstrumented comparison six59g was 2.610% slower
than ordinary. The original troll12 was 0.660% faster on the pair, or
1.115% in the layout test. Repeat the 13.4.92 worker test from the SXM
with the same command and input lengths.

| Job | Worker | Calls | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Cores | Delta % | SE | Won |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---|
| q59nw | mctrl50 | 10 | 993.725 | 59.49 | 0.877 | 990.00 | 308.25 | 63 | 0x4 | 0.0137 | +0.000 | 0.000 | 0/5 |
| q59nw | mfixed50 | 10 | 999.099 | 59.81 | 1.216 | 1020.00 | 308.53 | 64 | 0x4 | 0.0137 | +0.415 | 0.138 | 4/5 |
| q59nw | p56main | 10 | 1000.769 | 59.91 | 0.793 | 1020.00 | 308.17 | 64 | 0x4 | 0.0137 | +0.621 | 0.088 | 5/5 |
| q59nw | p56four | 10 | 999.246 | 59.82 | 0.948 | 1020.00 | 308.23 | 63 | 0x4 | 0.0137 | +0.521 | 0.131 | 5/5 |

Matched 10137600 units per worker on fresh requests. The projected pair
p56main is up 0.206% with SE 0.145 relative to mfixed50, positive in three
of five pairs.

**Revert the six-group design.** Neither test board supported the
additional fraction of rows sent through the small buffer. The full worker
with the original middle buffer gained 0.415%, SE 0.138 on this
development NVL and lost 1.384%, SE 0.063 on the SXM. There is no 400 W
measurement of this change. Treat the lower-clock gain with caution and
focus on reducing the extra cycles on the critical path. Keep the existing
worker for comparison.
