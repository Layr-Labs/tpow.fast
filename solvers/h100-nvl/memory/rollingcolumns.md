# Sliding intermediate columns, 19 Dec UTC

Hypothesis before editing the R46 test kernel. At 310 W, R46 kept two complete
three-row waves (4.5 MiB) live for 198 steps with 32 MiB of weights and
several simultaneous activation streams. A writer needs only the space used by
the portion of the previous wave that every reader has already transferred to
SMEM. Keep 16+L slots per row in visit order for two to fourteen trailing
256-column steps. The new wave overlaps only the first 16-L slots of its
predecessor. Return the existing 16 per-row permissions after the TMA response
for step 15-L. This leaves L stages for the next writer, simplifies the
readiness dependency, and keeps the full cluster empty/ready protocol unchanged.
There are still exactly 16 consumers of the row and 48 publishing warp groups.
Try one or two prefill waves. Predict a reduction of 0.28 to 1.97 MiB of active
intermediate storage and 20–80 us/pair at ~14 ms if L2 capacity or the
store-to-read delay is binding. A miss is informative if cache capacity is
already sufficient, the shorter credit distance drains the overlap window, or
the new address arithmetic displaces registers.

Use the actual XOR/phase visit order, with logical X/weight columns and bias
unchanged for the first product. Store both SW64 panels of each result in the
physical slot assigned to that visit. The second product fetches exactly
those two X panels alongside the original W request. Use the canonical mapping
on prefill, side, prefix and tail. The anchor row pairs are (462,463) and
(466,467). Slot 16 starts the next pair of 192-row tiles. All changes are
local to a single pair and ephemeral in the microbenchmark. Validate actual
offsets and overwrite windows over all placements before GPU work.

The host validator compiled with
`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links49a.cpp -o links49a && ./links49a`
passed 490 placements, 16,558,080 tiles, 264,929,280 stages and 75,264,000
peer checks. It compared both halves of all 594 × 16 physical slot assignments
to the actual transfers, kept previous tail addresses live, checked the exact
number of overlapping slots and sorted the dependency graph with distinct
early return and full completion nodes. No use of the next wave by any
reader precedes its own early return. The following writer can therefore
publish its wave before the next request must complete. Retired slots of older
waves are safe since a permission requires progress of all sixteen readers
through every visit of every earlier wave.

troll0 through troll11 keep 2,4,6,8,10,12,14,1,3,5,7,9 trailing slots,
one prefill and the step-14 writer wait. troll12 and troll13 use two
prefills with L=4 and 8. troll14 and troll15 try publishing before reset
on the one-prefill schedule with L=4 and 8. troll16 and troll17 use the
step-2 writer wait with L=8 and 12. troll18 and troll19 wait on step 15,
L=8 and 4. CUDA 13.4.92, sm_90a, same flags as [triples.md](triples.md).
No C7519 or spills in any of the twenty modules. 161 registers except for
162 in the two early publication versions.

Add the same thread-zero timing samples as
[triples.md](triples.md) for two different prefill lengths.
This checks for stalls at the early return and does not
replace the uninstrumented timing.

## Measurements

See [triplecredits.md](triplecredits.md) for the
same rental, control and column definitions.
The first comparison used 22 kernels including
the two controls. The following table compares
the initial timing pass on a different input.

```
VERIFY=1 RAND=493555 timeout -k2 41 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll0_0124563_8_0 troll1_0124563_8_0 troll2_0124563_8_0 troll3_0124563_8_0 troll4_0124563_8_0 troll5_0124563_8_0 troll6_0124563_8_0 troll7_0124563_8_0 troll8_0124563_8_0 troll9_0124563_8_0 troll10_0124563_8_0 troll11_0124563_8_0 troll12_0124563_8_0 troll13_0124563_8_0 troll14_0124563_8_0 troll15_0124563_8_0 troll16_0124563_8_0 troll17_0124563_8_0 troll18_0124563_8_0 troll19_0124563_8_0
VERIFY=1 RAND=4917 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll0_0124563_8_0 troll1_0124563_8_0 troll2_0124563_8_0 troll3_0124563_8_0 troll4_0124563_8_0 troll5_0124563_8_0 troll6_0124563_8_0 troll7_0124563_8_0 troll8_0124563_8_0 troll9_0124563_8_0 troll10_0124563_8_0 troll11_0124563_8_0 troll12_0124563_8_0 troll13_0124563_8_0 troll14_0124563_8_0 troll15_0124563_8_0 troll16_0124563_8_0 troll17_0124563_8_0 troll18_0124563_8_0 troll19_0124563_8_0
```

`RAND=494708 timeout -k3 106 /workspace/scope/rd46 16 10 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll0_0124563_8_0 troll1_0124563_8_0 troll2_0124563_8_0 troll3_0124563_8_0 troll4_0124563_8_0 troll5_0124563_8_0 troll6_0124563_8_0 troll7_0124563_8_0 troll8_0124563_8_0 troll9_0124563_8_0 troll10_0124563_8_0 troll11_0124563_8_0 troll12_0124563_8_0 troll13_0124563_8_0 troll14_0124563_8_0 troll15_0124563_8_0 troll16_0124563_8_0 troll17_0124563_8_0 troll18_0124563_8_0 troll19_0124563_8_0`

291 samples, 1050.0 MHz, 307.77 W, 69 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll13_0124563_8_0 | 1019.18 | 61.01 | 5.81 | +1.183 | 0.455 |
| troll12_0124563_8_0 | 1017.88 | 60.93 | 4.97 | +1.001 | 0.451 |
| troll19_0124563_8_0 | 1018.36 | 60.96 | 5.58 | +0.722 | 0.293 |
| troll3_0124563_8_0 | 1020.31 | 61.08 | 7.21 | +0.688 | 0.681 |
| troll11_0124563_8_0 | 1018.81 | 60.99 | 6.35 | +0.681 | 0.536 |
| troll5_0124563_8_0 | 1009.68 | 60.44 | 8.20 | +0.648 | 0.694 |
| troll18_0124563_8_0 | 1010.41 | 60.49 | 5.64 | +0.631 | 0.704 |
| troll9_0124563_8_0 | 1011.78 | 60.57 | 5.28 | +0.446 | 0.423 |
| troll8_0124563_8_0 | 1010.64 | 60.50 | 7.27 | +0.360 | 0.874 |
| troll1_0124563_8_0 | 1011.34 | 60.54 | 5.80 | +0.312 | 0.606 |
| troll10_0124563_8_0 | 1005.64 | 60.20 | 5.36 | +0.004 | 0.333 |
| pairfour_0124563_8_0 | 1014.95 | 60.76 | 5.16 | +0.000 | 0.000 |
| troll2_0124563_8_0 | 1000.87 | 59.91 | 5.75 | -0.019 | 0.572 |
| troll14_0124563_8_0 | 1011.21 | 60.53 | 6.58 | -0.061 | 0.714 |
| troll0_0124563_8_0 | 1003.01 | 60.04 | 6.48 | -0.112 | 0.521 |
| troll6_0124563_8_0 | 1008.07 | 60.35 | 6.57 | -0.124 | 0.590 |
| troll4_0124563_8_0 | 1009.18 | 60.41 | 6.00 | -0.268 | 0.715 |
| troll15_0124563_8_0 | 1006.30 | 60.24 | 2.35 | -0.281 | 0.413 |
| trio0_0124563_8_0 | 1001.40 | 59.95 | 3.20 | -0.340 | 0.449 |
| troll7_0124563_8_0 | 987.00 | 59.08 | 4.52 | -2.254 | 0.768 |
| troll17_0124563_8_0 | 957.92 | 57.34 | 3.35 | -4.911 | 0.586 |
| troll16_0124563_8_0 | 873.40 | 52.28 | 1.70 | -13.151 | 0.468 |

The initial input, four new 830,472,192-byte
comparisons and another input under memcheck
agreed for all twenty builds and both controls.
Compute Sanitizer reported zero errors. The
first two comparisons had substantial variance.
Follow up with the leading candidates and
both previous controls for longer measurements.

`RAND=491428 timeout -k3 151 /workspace/scope/rd46 56 14 0 pairfour_0124563_8_0 trio0_0124563_8_0 tcred14_0124563_8_0 tcred4_0124563_8_0 troll13_0124563_8_0 troll12_0124563_8_0 troll19_0124563_8_0`

431 samples, 1035.0 MHz, 308.13 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 1000.48 | 59.89 | 0.90 | +1.407 | 0.075 |
| troll13_0124563_8_0 | 999.64 | 59.84 | 0.86 | +1.320 | 0.028 |
| troll19_0124563_8_0 | 999.79 | 59.85 | 0.59 | +1.318 | 0.074 |
| trio0_0124563_8_0 | 997.54 | 59.71 | 0.88 | +1.077 | 0.071 |
| tcred4_0124563_8_0 | 996.70 | 59.66 | 1.03 | +1.043 | 0.072 |
| tcred14_0124563_8_0 | 995.32 | 59.58 | 0.80 | +0.845 | 0.070 |
| pairfour_0124563_8_0 | 987.27 | 59.10 | 0.74 | +0.000 | 0.000 |

troll12 improves on pairfour in all seven
matched comparisons, by 1.105% to 1.648%, and
on trio0 in all seven by a mean 0.327%, SE
0.087. The comparison with troll13 is closer
at +0.085%, SE 0.059, five of seven wins.
tcred14 and tcred4 did not improve on trio0.

## Cycle measurements

The sampling method and columns follow
[triples.md](triples.md). The instrumented
kernels agreed on every output byte with
beclock0. trclk1 is trio0. trclk4,5,6,7
use tcred14,4,3,18. trclk8,9,10,11 use
troll13,11,19,1. The standalone cycle samples
omit the paired prefix and suffix.

```
STAMPS=1 RAND=499412 timeout -k2 44 /workspace/scope/rd46 12 8 0 beclock0_0124563_8_0 trclk1_0124563_8_0 trclk4_0124563_8_0 trclk5_0124563_8_0 trclk6_0124563_8_0 trclk7_0124563_8_0 trclk8_0124563_8_0 trclk9_0124563_8_0 trclk10_0124563_8_0 trclk11_0124563_8_0 >data
```

```
beclock0 P 0.0 13.737 49850 49851 53894 49818 50382
beclock0 M 0.0 13.744 49916 49917 54041 49886 50568
beclock0 R 0.0 13.744 49932 49933 54077 49900 50577
beclock0 S 0.001 13.747 49907 50022 54156 49883 50758
trclk1 P 0.0 10.705 51178 51180 53930 50927 53305
trclk1 M 0.0 10.763 50895 50896 53778 51090 52658
trclk1 R 0.0 10.762 50924 50925 53822 51096 52592
trclk1 S 0.001 10.563 49842 49921 54710 49814 50528
trclk4 P 0.0 10.639 53182 53186 54374 53190 53766
trclk4 M 0.0 10.694 52752 52752 53722 52937 54138
trclk4 R 0.0 10.694 52918 52918 53698 53136 54359
trclk4 S 0.0 10.09 49862 49936 54695 49828 50579
trclk5 P 0.0 10.528 51071 51074 54022 50838 53372
trclk5 M 0.0 10.583 50782 50783 53700 50798 51342
trclk5 R -0.0 10.583 50820 50822 53660 50820 51470
trclk5 S 0.0 10.402 49858 49918 54596 49826 50576
trclk6 P 0.0 10.649 50860 50862 53510 50593 53324
trclk6 M 0.0 10.706 50613 50614 53648 50525 52354
trclk6 R 0.0 10.705 50609 50610 53666 50453 52316
trclk6 S 0.0 10.567 49847 49924 54772 49816 50528
trclk7 P 0.0 10.457 50790 50792 53905 50751 53308
trclk7 M 0.0 10.513 50554 50554 53722 50572 51671
trclk7 R -0.0 10.513 50562 50562 53683 50592 51693
trclk7 S 0.0 10.389 49850 49920 54774 49822 50572
trclk8 P 0.0 10.575 52063 52066 53908 51870 53435
trclk8 M 0.0 10.641 51843 51844 53822 51822 52681
trclk8 R 0.0 10.644 51870 51871 53904 51864 52611
trclk8 S 0.0 10.24 49845 49904 54622 49816 50520
trclk9 P 0.0 10.56 51212 51214 53814 51198 52162
trclk9 M 0.0 10.676 51263 51264 58173 51234 52129
trclk9 R 0.0 10.677 51304 51304 58192 51267 52248
trclk9 S 0.0 10.393 49842 49912 54420 49816 50512
trclk10 P 0.0 10.505 52081 52084 53850 52068 53169
trclk10 M 0.0 10.613 52092 52092 58310 52050 53040
trclk10 R 0.0 10.617 52138 52138 58402 52084 53146
trclk10 S 0.0 10.163 49842 49920 54642 49815 50547
trclk11 P 0.0 10.514 52094 52096 53883 52064 53105
trclk11 M 0.0 10.622 52096 52096 58354 52056 53070
trclk11 R 0.0 10.622 52096 52096 58308 52058 53052
trclk11 S 0.001 10.175 49838 49926 54614 49814 50527
```

The steady state of trclk8 takes 52,063
producer and 51,843 main consumer cycles per
step on this board, versus 51,178 and 50,895
for trclk1. The relative rate therefore cannot
be explained by fewer cycles. The clock rates
on the power-limited board vary with the kernels.
No claim about measured L2 hits or HBM traffic
follows from these software samples.

Keep the two-prefill schedule and L=4 as a
candidate. Test the full worker with the two
middle products sharing the input/output buffer.
Check the storage hints on the small working set.
Do not project this gain directly to a 400 W
worker. Even the older trio0 advantage varies
between +0.36% and +1.08% by board.
