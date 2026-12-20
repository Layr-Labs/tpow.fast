# Returning slots at different places in the product

## Before changes, 2026-12-19 UTC

The transfer for the last shared column must be complete before returning
capacity to the next writer. The extra ready check in
[returntiming.md](returntiming.md) hid almost all the cost of the release
for L=4, but the complete worker showed much less improvement at first.
Test if scheduling the same early return with a different L also affects
the difference in arrival times. When L is smaller the consumer has less
time to get ahead of the next writer and fewer bytes compete for L2. When
L is larger the interval in which the consumer can get ahead increases.
Changing this interval may matter more at high clock, where the normal
products have a latency advantage. Compare waits on even and odd slots
independently as the retirement of group 2 differs between the two. A
500-cycle change in the critical group per interior step is roughly 100 us
over two layers at 1 GHz, or 0.75% across the two products.

Keep two rows of prefill, a single output wave at a time, the step-14
writer wait and one extra ready check after both commits exactly one step
before the last overlapping slot. Use the same aligned byte operations and
compare 35 layouts, memory safety and uninstrumented graph timings.
Exclude L=15 since that would require issuing the return before the first
step. For L=1 the return follows the commits for 13 and precedes issue of
the following row, as required.

len65a1 through len65a14 return from thread 128 and len65b1 through
len65b14 from 256. Suffix 4 is omitted from both as cr62a2 and cr62a4
already handle that case. The controls are pairfour and troll12. The
two-prefill schedule and the expressions for the column addresses are
unchanged from [rollingcolumns.md](rollingcolumns.md). For L in 1 through
14 set last to 15-L. Wait on ready slot last%2 and parity (last/2)&1 after
issuing both commits for last-1. The async proxy fence and release to the
writer then follow. Nothing else changes. Before the extra phase check,
that group has waited on the same slot for last-2 when it exists. If last
is 1, the preceding wave or initialization establishes the starting
parity. Reuse cannot advance past this check as the group itself must
retire the operation on last before permitting the reuse.

```
for c in links65 links65a; do
    g++ -std=c++17 -O3 -Wall -Wextra -I "$src" "$c.cpp" -o "$c" && "./$c"
done
```

The two-prefill address check over all 14 tail lengths passed 490 cases,
16558080 tiles, 264929280 stages and 75264000 peer checks. The expanded
dependency test from [returntiming.md](returntiming.md) passed 980 cases
across both warpgroups on each of the 35 layouts. There were 136980480
nodes, 285321120 edges and 60838400 peer checks.

The 26 CUDA 12.8.93 builds used sm_90a and the commands in
[nexttile.md](nexttile.md). The cooperative function in each case had 160
registers, no spills, no C751x diagnostics, no local traffic, 32 static
IGMMA, six WARPGROUP.DEPBAR, two strong GPU reductions, six MEMBAR.ALL.GPU
and no suspected uniform register overlap in the poll loops.

## Missed dependency

On the second device of [returnworker.md](returnworker.md), with the same
orig control and unchanged power settings, the first device check stopped
producing output at len65b1 in layout 0123456 after passing the preceding
17 checks. Terminated this test after 27 s and canceled the two queued
checks before they ran. This version has last=14. The signaling lane in
group 2 waits for ready at step 14 while it is still responsible for
returning the slot for step 12. Its wait comes after both commits for 13,
before the drain of 12. A request for 14 needs the release of 12, which
needs the very lane waiting on 14. Reject every odd L when returning from
this group in this position. Group 1 drains at each step. For group 2 and
even L, last is odd, and the previous use of its slot was drained before
the current even step. The initial checker above counted the dependency on
odd-step submission but missed the edge from return to even-step
retirement. Add that edge and assert the resulting cycle for each affected
case. The three full-worker variants in returnworker.md use L=4 and do not
have this dependency.

`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links65b.cpp -o links65b && ./links65b` found 245 cycles across the 980 cases, one for each of the seven affected L values in each placement. The remaining 735 graphs were acyclic, with 102735360 nodes. All graphs taken together have 285368160 edges and 60838400 peer checks.

## Hardware checks

The SXM configuration, control measurements and CPU are in
[returnworker.md](returnworker.md). With `timeout -k3 62
/workspace/scope/weights8 10 6 655673 1 48 > data` the order 0124563 led
all ten passes. The corrected run matched all 830472192 output bytes of
the control on two inputs in all 737 cases. On the chosen layout, the
separate test matched another five inputs and the memcheck had zero
errors. The hardware data covers complete paired products on development
inputs. As in [returntiming.md](returntiming.md), the times exclude setup,
input generation and checks. No CPU usage sampled. The percentage of peak
uses 1979 TOPS. Changes and standard errors are from paired forward and
reverse trials relative to pairfour.

```
all=(pairfour troll12 cr62a2 cr62a4 len65a1 len65a2 len65a3 len65a5 len65a6 len65a7 len65a8 len65a9 len65a10 len65a11 len65a12 len65a13 len65a14 len65b1 len65b2 len65b3 len65b5 len65b6 len65b7 len65b8 len65b9 len65b10 len65b11 len65b12 len65b13 len65b14)
safe=(pairfour troll12 cr62a2 cr62a4 len65a1 len65a2 len65a3 len65a5 len65a6 len65a7 len65a8 len65a9 len65a10 len65a11 len65a12 len65a13 len65a14 len65b2 len65b6 len65b8 len65b10 len65b12 len65b14)
orders=(0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356)
grid() {
    local group order
    grid_cases=(pairfour_0124563_8_0 troll12_0124563_8_0)
    for order in "${orders[@]}"; do
        for group in "$@"; do grid_cases+=("${group}_${order}_8_0"); done
    done
}
# Original run, interrupted. See missed dependency above.
grid "${all[@]:2}"
VERIFY=1 RAND=654991 timeout -k2 69 /workspace/scope/rd46 1 1 0 "${grid_cases[@]}"
# Corrected run
grid "${safe[@]:2}"
VERIFY=1 RAND=654991 timeout -k2 55 /workspace/scope/rd46 1 1 0 "${grid_cases[@]}"
VERIFY=1 RAND=658837 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 troll12_0124563_8_0 cr62a2_0124563_8_0 cr62a4_0124563_8_0 len65a1_0124563_8_0 len65a2_0124563_8_0 len65a3_0124563_8_0 len65a5_0124563_8_0 len65a6_0124563_8_0 len65a7_0124563_8_0 len65a8_0124563_8_0 len65a9_0124563_8_0 len65a10_0124563_8_0 len65a11_0124563_8_0 len65a12_0124563_8_0 len65a13_0124563_8_0 len65a14_0124563_8_0 len65b2_0124563_8_0 len65b6_0124563_8_0 len65b8_0124563_8_0 len65b10_0124563_8_0 len65b12_0124563_8_0 len65b14_0124563_8_0
VERIFY=1 RAND=651027 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 troll12_0124563_8_0 cr62a2_0124563_8_0 cr62a4_0124563_8_0 len65a1_0124563_8_0 len65a2_0124563_8_0 len65a3_0124563_8_0 len65a5_0124563_8_0 len65a6_0124563_8_0 len65a7_0124563_8_0 len65a8_0124563_8_0 len65a9_0124563_8_0 len65a10_0124563_8_0 len65a11_0124563_8_0 len65a12_0124563_8_0 len65a13_0124563_8_0 len65a14_0124563_8_0 len65b2_0124563_8_0 len65b6_0124563_8_0 len65b8_0124563_8_0 len65b10_0124563_8_0 len65b12_0124563_8_0 len65b14_0124563_8_0
```

`RAND=656597 timeout -k3 216 /workspace/scope/rd46 20 18 0 pairfour_0124563_8_0 troll12_0124563_8_0 cr62a2_0124563_8_0 cr62a4_0124563_8_0 len65a1_0124563_8_0 len65a2_0124563_8_0 len65a3_0124563_8_0 len65a5_0124563_8_0 len65a6_0124563_8_0 len65a7_0124563_8_0 len65a8_0124563_8_0 len65a9_0124563_8_0 len65a10_0124563_8_0 len65a11_0124563_8_0 len65a12_0124563_8_0 len65a13_0124563_8_0 len65a14_0124563_8_0 len65b2_0124563_8_0 len65b6_0124563_8_0 len65b8_0124563_8_0 len65b10_0124563_8_0 len65b12_0124563_8_0 len65b14_0124563_8_0`

390 samples, 1575.0 MHz, 698.33 W, 74 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1663.60 | 84.06 | 1.63 | +0.000 | 0.000 |
| len65b14_0124563_8_0 | 1640.51 | 82.90 | 1.95 | -1.400 | 0.106 |
| len65a11_0124563_8_0 | 1636.90 | 82.71 | 2.57 | -1.402 | 0.105 |
| len65a13_0124563_8_0 | 1636.41 | 82.69 | 1.77 | -1.448 | 0.137 |
| len65a14_0124563_8_0 | 1638.78 | 82.81 | 1.83 | -1.459 | 0.142 |
| len65a6_0124563_8_0 | 1637.81 | 82.76 | 3.34 | -1.473 | 0.184 |
| len65b6_0124563_8_0 | 1637.35 | 82.74 | 1.40 | -1.476 | 0.134 |
| len65a8_0124563_8_0 | 1637.05 | 82.72 | 2.72 | -1.487 | 0.209 |
| len65b10_0124563_8_0 | 1636.15 | 82.68 | 1.22 | -1.505 | 0.137 |
| cr62a4_0124563_8_0 | 1638.95 | 82.82 | 2.88 | -1.508 | 0.189 |
| len65a5_0124563_8_0 | 1640.02 | 82.87 | 2.27 | -1.537 | 0.189 |
| len65b8_0124563_8_0 | 1636.71 | 82.70 | 2.06 | -1.558 | 0.157 |
| len65a7_0124563_8_0 | 1634.03 | 82.57 | 3.06 | -1.565 | 0.096 |
| len65a9_0124563_8_0 | 1635.95 | 82.67 | 2.11 | -1.571 | 0.143 |
| len65b12_0124563_8_0 | 1635.66 | 82.65 | 1.39 | -1.582 | 0.057 |
| cr62a2_0124563_8_0 | 1638.76 | 82.81 | 1.95 | -1.595 | 0.107 |
| len65a12_0124563_8_0 | 1636.90 | 82.71 | 2.25 | -1.619 | 0.118 |
| len65a10_0124563_8_0 | 1634.80 | 82.61 | 1.72 | -1.630 | 0.104 |
| troll12_0124563_8_0 | 1614.44 | 81.58 | 1.74 | -2.952 | 0.112 |
| len65a3_0124563_8_0 | 1609.02 | 81.30 | 1.71 | -3.337 | 0.138 |
| len65b2_0124563_8_0 | 1583.56 | 80.02 | 1.45 | -4.886 | 0.132 |
| len65a2_0124563_8_0 | 1580.52 | 79.86 | 1.60 | -4.959 | 0.141 |
| len65a1_0124563_8_0 | 1520.66 | 76.84 | 1.86 | -8.519 | 0.141 |

The best two averaged 1.400% and 1.402% behind separate products. Check if
these choices are distinguishable from L=4 on a repeat. Also compare the
polling and step measurements against the 310 W NVL. Same diagnostics,
commands and column definitions as in [returntiming.md](returntiming.md).
For brevity show one cluster per type plus the side path. Both sets of
diagnostic checksums matched the NVL.

```
OBSERVE=1 RAND=621482 timeout -k3 48 /workspace/scope/rd61 14 8 0 wx61b_0124563_8_0 wx62a0_0124563_8_0 wx62a4_0124563_8_0 wx62b0_0124563_8_0 wx62b4_0124563_8_0 wx62c4_0124563_8_0 >data
STAMPS=1 RAND=623844 timeout -k3 48 /workspace/scope/rd60 20 8 0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60ra0_0124563_8_0 fg60ra4_0124563_8_0 fg60rb0_0124563_8_0 fg60rb4_0124563_8_0 fg60rc4_0124563_8_0 >data
wx61b 0 8736.0 2329.645 1740.0 2341.5 2906.5 3399.5 4097.5 2296.5 2382.0 4.69 100.0
wx61b 1 8832.0 1173.374 610.0 1176.5 1959.5 2640.0 3288.5 1131.0 1217.0 1.69 52.457
wx62a0 0 8736.0 635.118 571.0 613.0 717.5 886.5 1417.0 635.0 634.5 1.004 0.441
wx62a0 1 8832.0 2179.861 1534.0 2164.0 2704.5 3133.5 3605.0 2216.5 2170.0 3.054 98.777
wx62a4 0 8736.0 634.783 571.0 613.0 729.0 837.5 1473.0 632.5 636.0 1.003 0.315
wx62a4 1 8832.0 1863.33 1197.5 1935.5 2589.0 2823.0 3365.5 1923.5 1808.5 2.622 93.886
wx62b0 0 8736.0 1962.242 1450.0 1971.5 2510.0 2989.5 3452.5 1916.5 2004.5 3.854 99.828
wx62b0 1 8832.0 3400.457 2847.0 3351.0 3957.0 4497.0 5246.0 3395.5 3405.5 4.84 100.0
wx62b4 0 8736.0 861.884 592.5 718.0 1230.0 1741.5 2216.5 819.0 900.5 1.432 36.899
wx62b4 1 8832.0 1504.43 700.0 1434.5 2189.5 2640.5 3113.0 1484.5 1501.5 2.115 81.058
wx62c4 0 8736.0 641.867 578.0 618.0 734.0 908.0 1318.0 640.5 643.0 1.006 0.567
wx62c4 1 8832.0 1652.01 874.0 1666.5 2313.0 2680.5 3264.5 1673.5 1620.0 2.323 88.428
beclock0 0 16 0.0 8167.2 50118 50119 50060 50141 55968 50069 50948
beclock0 4 16 -0.1 8161.4 50198 50200 50196 50146 56157 50109 51253
beclock0 7 20 0.4 8170.5 50152 50228 50164 50138 55484 50076 51292
trk59 0 16 0.0 6546.7 53013 53016 52756 52785 55096 52750 54394
trk59 4 16 -0.1 6581.8 52764 52764 52787 52803 54962 52750 54066
trk59 7 20 0.0 6267.7 50119 50262 50088 50066 58042 50031 51280
fg60ra0 0 16 0.0 6432.2 51410 51413 51143 51152 55045 51149 54236
fg60ra0 4 16 -0.2 6466.2 51064 51064 51056 51074 55223 51034 52064
fg60ra0 7 20 0.4 6357.9 50155 50254 50064 50164 57776 50068 51516
fg60ra4 0 16 0.0 6461.1 51399 51402 51136 51142 55047 51137 54209
fg60ra4 4 16 -0.2 6495.1 51123 51124 51125 51128 55016 51122 52160
fg60ra4 7 20 0.4 6378.3 50187 50274 50105 50203 57694 50103 51547
fg60rb0 0 16 0.0 6517.9 52556 52560 52278 52314 54812 52278 54210
fg60rb0 4 16 -0.2 6551.5 52039 52039 52024 52058 55101 52013 53333
fg60rb0 7 20 0.4 6302.9 50120 50276 50089 50108 58166 50038 51522
fg60rb4 0 16 0.0 6383.2 51691 51694 51414 51438 55164 51428 54426
fg60rb4 4 16 -0.1 6417.0 51480 51480 51473 51467 55586 51466 52534
fg60rb4 7 20 0.0 6272.4 50202 50318 50108 50197 58318 50100 51518
fg60rc4 0 16 0.0 6437.0 51635 51638 51382 51388 54603 51386 53786
fg60rc4 4 16 -0.1 6471.3 51352 51352 51374 51354 54858 51351 52490
fg60rc4 7 20 0.3 6329.4 50210 50353 50116 50256 57648 50123 51632
```

For a4 the average writer check fell from 2330 cycles to 635 and only
0.315% retried. The reader mean rose from 1173 to 1863 cycles. The first
interior segment of cluster 0 fell from 52756 to 51136 cycles. That
remains 1076 more than in the independent control. This is a per-step
measurement. The buffered grid has fewer steps than the control and also
runs a prefix and suffix.

`RAND=654872 timeout -k3 94 /workspace/scope/rd46 28 24 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 cr62a4_0124563_8_0 len65b14_0124563_8_0 len65a11_0124563_8_0`

154 samples, 1575.0 MHz, 698.32 W, 73 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1655.44 | 83.65 | 6.02 | +0.000 | 0.000 |
| cr62a2_0124563_8_0 | 1638.44 | 82.79 | 3.75 | -0.894 | 0.473 |
| cr62a4_0124563_8_0 | 1633.37 | 82.54 | 5.43 | -1.019 | 0.488 |
| len65a11_0124563_8_0 | 1635.65 | 82.65 | 3.22 | -1.227 | 0.414 |
| len65b14_0124563_8_0 | 1631.12 | 82.42 | 3.22 | -1.684 | 0.217 |

Reverted. The two longer L values were slower than both L=4 controls in
the repeat. With the larger spread on this input the small differences
between the four buffered workers are inconclusive. The two-product time
increased sharply below L=4. Keep the existing size and the extra wait on
thread 128 for the buffered kernel.
