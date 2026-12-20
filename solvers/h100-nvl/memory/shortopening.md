# Five steps to prepare the opening

## Hypothesis before editing, 2026-12-19 UTC

On the second device the [combined worker](tworeleases.md) shows little
advantage from the opening pair in the first few runs. The
[trace](combinedtrace.md) confirms there is no long retry or serialized
section. There are still 128 rows that go through the first general pass
and another 128 through the last. Of the 20 independent readers, four
always take 58 rows computed before the other groups start. These rows
match a stream of every fourth visit on the third producer rank. Publish
those too, using the same single direction as on the fourth rank. With the
extra supply it should be possible to use 32 rows at each end, 256 full
central visits, and prefill entirely on the first 112 blocks. The total
nominal step count stays at 265. An extra 66 intermediate rows in the
rolling buffers and about 80 more one-way handoffs, including a smaller
prefill and ending, could improve the pair by 0.3 to 0.6%. Stop if the
extra independent rotation stalls the producers or the shorter launches
cost too much.

Keep the current physical activation layout. Compute 30 regular rows in
five steps on six main clusters. Two extra rows from the other eight
product blocks in the last cluster use four steps, while the other eight
blocks feed the embedding. For the central pass keep four embedding
blocks, 64 first-layer blocks and 44 second-layer blocks. Run sixteen of
the separate twenty second-layer blocks from rank three. Four take a
complete output row every four steps on rank two at times 3, 7, 11 and so
on. Retain the previous twelve-block peer group on the other three of four
steps of that rank. Reserve separate replay counts and entire rows in the
full grid allocation for both independent sets. Check fast, late, forced
and partial retry timing, the published row indices, physical storage
disjointness and the placement of all rows in the last four steps before
performance work. Compare full random output bytes with the independent
control and test both prefill and central data under the memory checker.

## Cases

Use an even number of prepared rows L on the sixteen independent blocks
and T prepared rows on the four others. Physical rows 0 through L-1 and L
through L+T-1 are the two starting points. Two fast rank and three
rotating rank readers receive one prefill each. The ordinary four-step
close reads 32 consecutive rows starting at L+T+5. In order these contain
32-L-T-5 precomputed rows, L late rows from rank three, T late rows from
the four-block set of rank two, its other three late rows and one from
each fast rank. The permanent handoffs start at 64 and 320. They finish
before the first rolling slots at 424 and 432. Use publication and return
arrays of 1024 words each and two replay counters. On a timeout let all 16
output blocks recompute every column of each remaining row from that
reader group. Run both groups as a single kernel of 32 blocks. No retry
work is needed if both counts are zero.

The first check on a passed 35 placements. CUDA 12.8.93 compiled a, h, u
and z with 162 to 168 registers on the main kernel and no spills. Use
default L=T=2, phase 24 on the first independent set and zero on the
second, three posts per main producer block after the next matrix issue,
and 4 bands of embedding input. On the four independent blocks alternate
the direction of the column walk. Compare T=1 and 3, L=T=4, L=8 and T=6,
the two phase choices and the two publication protocols. Test straight
order on the four blocks. Also use a larger embedding buffer.

Verification only. On x and y launch the readers first and last,
respectively, with L=4 and T=2. Force a miss in both groups at step 136 on
u and just one of the four blocks on v. Force a miss at step 255 on the
sixteen for w, and at 252 on the four for z.

## Host verification

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos94.cpp -o pos94 && ./pos94
cases 490 tiles 16558080 stages 264929280 peer checks 210739200 acyclic
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" links94.cpp -o links94 && ./links94
cases 8 nodes 66064384 edges 123885936 peers 26476544
```

All 14 schedules across 35 layouts passed checks of tile placement,
activation and weight reuse, bias banks, peer access, mutually exclusive
slot ownership, publication counts and replay addresses for both groups.
The 699 rolling tile rows consist of 510 fast and 189 rotating. The other
357 have dedicated physical positions. The detailed dependency model
checked a, h, c, j, d, e, b and n on layout 0124356. All 8258048 nodes
sorted in each. The two independent sets have bounded attempts and never
delay the cooperative grid. Standalone driver rd94 was built with CUDA
12.8.93. Read both counters after the join and compare the entire second
activation to the independent products on fresh inputs.

## Build check

All 20 candidates compiled at CUDA 12.8.93. There were no C751 messages,
stack frames, register spills or candidates for an ambiguous barrier poll
in the checked kernels. The main, independent and replay kernels used 162
to 168, 164 and 154 to 155 registers respectively.

```
for t in sc94{a..n} sc94{u..z}; do
    "$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$t.cu" -L "$root/lib" -o "$tmp/bin128/$t.so"
    "$tmp/cuda134/bin/cuobjdump" -sass "$tmp/bin128/$t.so" > "$tmp/bin128/$t.sass"
done
```

## Baseline and comparison

NVIDIA H100 NVL at the default 310 W, driver 595.112.13, AMD EPYC 9454,
2026-12-19 UTC. On the same allocation as the
[projection](shortprojection.md) and [timing](shortcycles.md) experiments.
The untouched fdb2f20 worker built with CUDA 13.4.92 passed its KATs and
ran at 1009.159 and 1016.149 TOPS. Median 1012.654 or 60.62% of nominal,
spread 0.690%, 1012.50 MHz, 308.15 W, maximum 48 °C, mask 0x4, maximum
0.0067 CPU cores. No clock or power adjustments. The weight test chose
0124563 on all ten rounds with a 14.02% time gap to 0451236. These are
development tests.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 947537 1 48 > data
args=(fepr0_0124563_8_0 eb72n_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0)
for order in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for name in sc94a sc94b sc94c sc94d sc94e sc94f sc94g sc94h sc94i sc94j sc94k sc94l sc94m sc94n; do
        args+=("${name}_${order}_8_0")
    done
done
VERIFY=1 RAND=947392 timeout -k2 95 /workspace/scope/rd94 1 1 0 "${args[@]}"
VERIFY=1 RAND=944407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd94 1 1 0 fepr0_0124563_8_0 eb72n_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 sc94a_0124563_8_0 sc94b_0124563_8_0 sc94c_0124563_8_0 sc94d_0124563_8_0 sc94e_0124563_8_0 sc94f_0124563_8_0 sc94g_0124563_8_0 sc94h_0124563_8_0 sc94i_0124563_8_0 sc94j_0124563_8_0 sc94k_0124563_8_0 sc94l_0124563_8_0 sc94m_0124563_8_0 sc94n_0124563_8_0 sc94u_0124563_8_0 sc94v_0124563_8_0 sc94w_0124563_8_0 sc94x_0124563_8_0 sc94y_0124563_8_0 sc94z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=945045 timeout -k2 50 /workspace/scope/rd94 1 4 0 fepr0_0124563_8_0 eb72n_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 sc94a_0124563_8_0 sc94b_0124563_8_0 sc94c_0124563_8_0 sc94d_0124563_8_0 sc94e_0124563_8_0 sc94f_0124563_8_0 sc94g_0124563_8_0 sc94h_0124563_8_0 sc94i_0124563_8_0 sc94j_0124563_8_0 sc94k_0124563_8_0 sc94l_0124563_8_0 sc94m_0124563_8_0 sc94n_0124563_8_0 sc94u_0124563_8_0 sc94v_0124563_8_0 sc94w_0124563_8_0 sc94x_0124563_8_0 sc94y_0124563_8_0 sc94z_0124563_8_0
```

All 494 cases agreed on the complete 830472192 bytes. Across 980
observations of the 14 new schedules the recorded replay counts were all
zero for both sets of readers.

All 24 passed once under memcheck with no errors and four times with
direct launches. Memcheck induced 244 to 254 wide and 54 to 63 narrow
replays on the normal kernels. Ordinary direct launches needed none. All
five direct observations of the six extra cases u, v, w, x, y and z gave
exactly (120, 30), (0, 30), (1, 0), (252, 62), (0, 0) and (0, 1) rows of
recovery respectively.

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1670.5 TOPS.

`DIRECT=1 RAND=942194 timeout -k3 135 /workspace/scope/rd55 18 16 0 sf87a_0124563_8_0 sf87h_0124563_8_0 fepr0_0124563_8_0 sc94a_0124563_8_0 sc94b_0124563_8_0 sc94c_0124563_8_0 sc94d_0124563_8_0 sc94e_0124563_8_0 sc94f_0124563_8_0 sc94g_0124563_8_0 sc94h_0124563_8_0 sc94i_0124563_8_0 sc94j_0124563_8_0 sc94k_0124563_8_0 sc94l_0124563_8_0 sc94m_0124563_8_0 sc94n_0124563_8_0`

381 samples, 1035.0 MHz, 308.18 W, 64 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc94b_0124563_8_0 | 1007.67 | 60.32 | 2.83 | +0.664 | 0.175 |
| sc94i_0124563_8_0 | 1009.20 | 60.41 | 1.88 | +0.638 | 0.133 |
| sc94g_0124563_8_0 | 1005.00 | 60.16 | 2.52 | +0.436 | 0.138 |
| sc94f_0124563_8_0 | 1003.85 | 60.09 | 2.04 | +0.371 | 0.168 |
| sc94l_0124563_8_0 | 1002.88 | 60.03 | 2.46 | +0.357 | 0.178 |
| sc94m_0124563_8_0 | 1003.63 | 60.08 | 2.11 | +0.270 | 0.210 |
| sc94k_0124563_8_0 | 1002.05 | 59.99 | 1.79 | +0.211 | 0.151 |
| sc94a_0124563_8_0 | 1001.66 | 59.96 | 1.65 | +0.175 | 0.170 |
| sc94c_0124563_8_0 | 1001.43 | 59.95 | 1.90 | +0.091 | 0.134 |
| sf87a_0124563_8_0 | 1001.19 | 59.93 | 2.55 | +0.000 | 0.000 |
| sc94h_0124563_8_0 | 1000.10 | 59.87 | 2.06 | -0.065 | 0.181 |
| sf87h_0124563_8_0 | 999.16 | 59.81 | 1.84 | -0.107 | 0.185 |
| sc94j_0124563_8_0 | 995.11 | 59.57 | 2.03 | -0.419 | 0.201 |
| sc94d_0124563_8_0 | 997.72 | 59.73 | 2.54 | -0.443 | 0.071 |
| fepr0_0124563_8_0 | 989.55 | 59.24 | 2.46 | -0.992 | 0.222 |
| sc94e_0124563_8_0 | 987.81 | 59.13 | 2.21 | -1.180 | 0.227 |
| sc94n_0124563_8_0 | 983.00 | 58.84 | 1.92 | -1.760 | 0.091 |

The three variants that prefill just one row for the four blocks led this
test. Increasing the number of embedding bands to six lost 1.760%. The
longer lead of eight on the wider group and six on the smaller one lost
1.180%. Retest the short leads against the two earlier schedules and the
independent reference, with a different input and longer samples. Include
l to compare just a change of phase.

## Repeat against the independent products

`DIRECT=1 RAND=942692 timeout -k3 118 /workspace/scope/rd55 26 24 0 fepr0_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 sc94b_0124563_8_0 sc94i_0124563_8_0 sc94g_0124563_8_0 sc94l_0124563_8_0`

326 samples, 1035.0 MHz, 308.79 W, 67 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc94i_0124563_8_0 | 1007.88 | 60.33 | 2.52 | +1.586 | 0.193 |
| sc94g_0124563_8_0 | 1003.79 | 60.09 | 2.71 | +1.191 | 0.207 |
| sc94b_0124563_8_0 | 1004.40 | 60.13 | 1.93 | +1.160 | 0.134 |
| sc94l_0124563_8_0 | 1002.83 | 60.03 | 1.44 | +1.077 | 0.116 |
| sf87h_0124563_8_0 | 1001.52 | 59.95 | 1.47 | +0.921 | 0.131 |
| sf87a_0124563_8_0 | 1000.48 | 59.89 | 1.43 | +0.702 | 0.129 |
| fepr0_0124563_8_0 | 993.74 | 59.49 | 1.63 | +0.000 | 0.000 |

The gain carried to the second input for i, with 1.586 percent against
independent products versus 0.921 percent for sf87h. Include both b and i
with sf87h as the direct reference for one last comparison.

## Direct repeat against sf87h

`DIRECT=1 RAND=943019 timeout -k3 47 /workspace/scope/rd55 19 18 0 sf87h_0124563_8_0 sf87a_0124563_8_0 sc94b_0124563_8_0 sc94i_0124563_8_0`

107 samples, 1035.0 MHz, 308.82 W, 67 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc94i_0124563_8_0 | 1010.31 | 60.48 | 6.82 | +1.623 | 0.766 |
| sf87a_0124563_8_0 | 999.76 | 59.85 | 5.68 | +0.688 | 0.748 |
| sc94b_0124563_8_0 | 1000.88 | 59.91 | 8.00 | +0.564 | 0.302 |
| sf87h_0124563_8_0 | 999.59 | 59.84 | 4.94 | +0.000 | 0.000 |

## Paired checks on the finalists

Use the same observed pairs, changing only the denominator. The median of
the paired differences and the number of positive pairs show the effect of
unusually slow trials.

| Candidate | Reference | Experiment | Pairs | Mean % | SE | Median % | Wins |
|---|---|---|---:|---:|---:|---:|---:|
| sc94i | sf87a | screen | 8 | +0.638 | 0.133 | +0.634 | 8 |
| sc94i | sf87a | repeat | 12 | +0.878 | 0.154 | +0.817 | 12 |
| sc94i | sf87a | final | 9 | +0.929 | 0.168 | +0.791 | 9 |
| sc94i | sf87h | screen | 8 | +0.747 | 0.129 | +0.674 | 8 |
| sc94i | sf87h | repeat | 12 | +0.659 | 0.122 | +0.603 | 11 |
| sc94i | sf87h | final | 9 | +1.623 | 0.766 | +0.810 | 8 |
| sc94b | sf87a | screen | 8 | +0.664 | 0.175 | +0.469 | 8 |
| sc94b | sf87a | repeat | 12 | +0.456 | 0.137 | +0.625 | 8 |
| sc94b | sf87a | final | 9 | -0.087 | 0.688 | +0.490 | 7 |
| sc94b | sf87h | screen | 8 | +0.774 | 0.179 | +0.731 | 7 |
| sc94b | sf87h | repeat | 12 | +0.238 | 0.120 | +0.209 | 10 |
| sc94b | sf87h | final | 9 | +0.564 | 0.302 | +0.154 | 7 |

## Decision

Advance i. The relative change versus sf87a was positive in all 29 pairs
including the two repeats. Gains versus sf87h were less stable in the
final series, with an unusually wide spread for all four candidates. The
medians suggest about 0.6 to 0.8 percent. Keep b as a second choice for
checking the effect of changing publication. [Clock
traces](shortcycles.md) on the related builds support using four blocks on
the rotating work. Measure the complete worker before changing the solver.
