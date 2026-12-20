# Overlapping the return of a sliding buffer

## Hypothesis before editing, 2026-12-19 UTC

The [measured return instruction sequence](nexttile.md) takes about 1380
cycles on the 310 W NVL. At L=4 the consumer pays this after waiting for
step 11 and before submitting its matrix instructions. Only one thread per
block signals. The other warpgroups may still overlap the operation, but
the release barrier of the same step includes the signaling warp. The
writer had a median wait of 2021 cycles. The return moved in [the earlier
study](triplecredits.md) was at the end of the last step of a larger ring.
Moving the return at step 11 is different because four more steps follow
and group 2 has not drained from step 10 at the time of the return. Test
placing the return after committing step 10 with an explicit wait for the
transfer response of 11. Test it after the step 11 commits as well. If it
can overlap the drain of the matrix work, recovering 500 cycles would be
about 0.75% across the two products at fixed clock.

Try each warpgroup's first warp and another warp. Keep the 16 releases and
48 forward signals per row. Every return follows the DMA completion of the
last overlapping slot, as well as a global async proxy fence. Keep the two
stages and the writer's wait at request 14. Test the most promising
earlier returns with the producer checking at 15. Use the same byte,
layout and memcheck tests. Check the release and wait sequence in the
generated instructions. Avoid counting any instrumentation in the timing
runs.

## Cases

The cr62 modules use the following positions and suffixes.

| Letters | Return signal | Writer check |
|---|---|---|
| a | After both commits for 10, extra wait for 11 | 14 |
| b | After both commits for 11 | 14 |
| c | Before both commits for 11, as in troll12 | 14 |
| d | Same as a | 15 |
| e | Same as b | 15 |

Suffix 0, 1, 2, 3, 4 and 5 indicate threads 0, 32, 128, 160, 256 and 288,
respectively. d and e only test 0 and 4. c0 would be troll12 and is
omitted.

The first host build missed the schedule include. The corrected test `g++
-std=c++17 -O3 -Wall -Wextra -I "$src" check62.cpp -o check62 &&
./check62` visited 108 combinations across three layouts. The larger test
`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links62a.cpp -o links62a &&
./links62a` explicitly required publication before the next step zero and
following step one requests could proceed through the next product. It
passed 1260 cases, 176117760 nodes, 366720480 dependencies, 78220800 peer
checks. For each of 35 layouts it covers six returns, three issue moments
and two checks on four communicating waves and two prefills, with local
slot release, remote credit, next request, stagger and per-tile
dependencies. The full row assignment and buffer overlap windows are
unchanged from [rollingcolumns.md](rollingcolumns.md).

Static inspection of the cooperative function in the 21 builds found both
strong GPU reductions with the corresponding async proxy fence on the
return. For the a and d cases the extra phase check comes after the last
IGMMA. The return is 12 instructions after that check and 9 before the
next WARPGROUP.DEPBAR. For b and e the return is 12 instructions after the
last IGMMA and 14 before the next WARPGROUP.DEPBAR. For c it is 15
instructions before the next IGMMA.

## Measurements

H100 NVL at the provider default of 310 W, driver 595.112.07, EPYC 9374F.
CUDA 12.8.93, sm_90a and the commands in [the previous
study](nexttile.md). The 21 development and 10 new diagnostic builds all
used 160 registers with no spills, stack, C7519 or suspected
uniform-register overlaps in co_pair. First measured fdb2f20 with `REPS=1
UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u
/workspace/mirror.py orig`. The worker passed KAT and gave 990.019 TOPS
median on two trials, 59.26% of peak, 0.140% spread, median 975 MHz and
308.45 W, maximum 48 C, mask 0x4, maximum 0.0087 CPU cores. `timeout -k3
62 /workspace/scope/weights8 10 6 625673 1 48 > data` picked 0124563 on
all ten inputs.

Each of the 36 modules matched all 830472192 output bytes of the control
on the initial input and four further inputs. A separate set passed on all
35 layouts on two inputs, 737 cases including both controls.

```
VERIFY=1 RAND=628837 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 troll12_0124563_8_0 cr62a0_0124563_8_0 cr62a1_0124563_8_0 cr62a2_0124563_8_0 cr62a3_0124563_8_0 cr62a4_0124563_8_0 cr62a5_0124563_8_0 cr62b0_0124563_8_0 cr62b1_0124563_8_0 cr62b2_0124563_8_0 cr62b3_0124563_8_0 cr62b4_0124563_8_0 cr62b5_0124563_8_0 cr62c1_0124563_8_0 cr62c2_0124563_8_0 cr62c3_0124563_8_0 cr62c4_0124563_8_0 cr62c5_0124563_8_0 cr62d0_0124563_8_0 cr62d4_0124563_8_0 cr62e0_0124563_8_0 cr62e4_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60ra0_0124563_8_0 fg60ra4_0124563_8_0 fg60rb0_0124563_8_0 fg60rb4_0124563_8_0 fg60rc4_0124563_8_0 wx61b_0124563_8_0 wx62a0_0124563_8_0 wx62a4_0124563_8_0 wx62b0_0124563_8_0 wx62b4_0124563_8_0 wx62c4_0124563_8_0
args=(pairfour_0124563_8_0 troll12_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for i in a0 a1 a2 a3 a4 a5 b0 b1 b2 b3 b4 b5 c1 c2 c3 c4 c5 d0 d4 e0 e4; do args+=("cr62${i}_${o}_8_0"); done
done
VERIFY=1 RAND=624991 timeout -k2 60 /workspace/scope/rd46 1 1 0 "${args[@]}"
```

### Diagnostic results

The memcheck over all 36 modules matched both inputs with zero errors.

```
VERIFY=1 RAND=625641 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 troll12_0124563_8_0 cr62a0_0124563_8_0 cr62a1_0124563_8_0 cr62a2_0124563_8_0 cr62a3_0124563_8_0 cr62a4_0124563_8_0 cr62a5_0124563_8_0 cr62b0_0124563_8_0 cr62b1_0124563_8_0 cr62b2_0124563_8_0 cr62b3_0124563_8_0 cr62b4_0124563_8_0 cr62b5_0124563_8_0 cr62c1_0124563_8_0 cr62c2_0124563_8_0 cr62c3_0124563_8_0 cr62c4_0124563_8_0 cr62c5_0124563_8_0 cr62d0_0124563_8_0 cr62d4_0124563_8_0 cr62e0_0124563_8_0 cr62e4_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60ra0_0124563_8_0 fg60ra4_0124563_8_0 fg60rb0_0124563_8_0 fg60rb4_0124563_8_0 fg60rc4_0124563_8_0 wx61b_0124563_8_0 wx62a0_0124563_8_0 wx62a4_0124563_8_0 wx62b0_0124563_8_0 wx62b4_0124563_8_0 wx62c4_0124563_8_0
OBSERVE=1 RAND=621482 timeout -k3 48 /workspace/scope/rd61 14 8 0 wx61b_0124563_8_0 wx62a0_0124563_8_0 wx62a4_0124563_8_0 wx62b0_0124563_8_0 wx62b4_0124563_8_0 wx62c4_0124563_8_0 >data
STAMPS=1 RAND=623844 timeout -k3 48 /workspace/scope/rd60 20 8 0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60ra0_0124563_8_0 fg60ra4_0124563_8_0 fg60rb0_0124563_8_0 fg60rb4_0124563_8_0 fg60rc4_0124563_8_0 >data
```

As in [the transfer comparison](nexttile.md), wx61b counts polls in
troll12. The two characters following wx62 and fg60r select the cr62
version being timed. All columns have the same meaning as in the transfer
comparison. Medians over eight recordings of each kind.

```
wx61b 0 8736.0 1928.572 1651.5 1987.5 2359.5 2677.5 3115.5 1901.5 1952.5 4.6 100.0
wx61b 1 8832.0 700.286 568.0 604.0 1041.5 1658.0 2021.5 701.5 698.0 1.195 17.957
wx62a0 0 8736.0 571.112 547.0 571.0 595.0 611.0 941.0 570.0 572.0 1.0 0.0
wx62a0 1 8832.0 1907.727 1604.5 1705.0 2359.0 2585.5 2728.0 1912.5 1911.5 3.333 99.983
wx62a4 0 8736.0 571.191 545.0 571.0 595.0 611.0 851.0 570.5 572.0 1.0 0.0
wx62a4 1 8832.0 1519.467 1006.0 1644.0 1719.0 2363.0 2638.0 1510.5 1539.5 2.779 99.292
wx62b0 0 8736.0 1223.361 940.0 1312.5 1605.0 1811.5 2238.0 1215.0 1217.5 2.693 98.466
wx62b0 1 8832.0 2530.7 2279.5 2510.5 2933.5 3206.5 3558.5 2531.5 2544.0 4.233 100.0
wx62b4 0 8736.0 635.889 554.0 582.0 954.0 1068.0 1490.0 634.0 643.5 1.152 14.309
wx62b4 1 8832.0 1068.001 564.0 1004.0 1651.0 1873.5 2507.0 1040.5 1087.0 2.028 84.171
wx62c4 0 8736.0 579.278 550.0 574.0 606.0 688.0 1058.0 578.5 578.5 1.001 0.103
wx62c4 1 8832.0 1411.548 1027.5 1604.5 1805.5 2352.5 2675.0 1417.5 1422.0 2.532 98.387
```

Both a0 and a4 eliminate retries by the producer. The mean polling
intervals fell from 1929 to 571 cycles. The consumer almost always
retried, with means of 1908 and 1519 cycles versus 700 with troll12. The
results for b0 and b4 also suggest a material difference between the two
issuing groups at the step 11 commit.

```
beclock0 0 16 0.0 13736.5 49819 49820 49782 49833 53916 49788 50418
beclock0 1 16 0.0 13736.5 49819 49820 49782 49834 53964 49790 50386
beclock0 2 16 0.0 13736.6 49818 49819 49781 49834 53897 49790 50410
beclock0 3 16 0.0 13745.4 49876 49877 49833 49896 53813 49842 50522
beclock0 4 16 0.0 13741.1 49856 49856 49851 49871 54160 49822 50494
beclock0 5 16 0.0 13741.1 49856 49857 49850 49870 54122 49824 50504
beclock0 6 16 0.0 13745.9 49894 49894 49866 49899 54140 49860 50510
beclock0 7 20 0.5 13746.1 49856 49900 49848 49868 54316 49820 50544
trk59 0 16 0.0 10485.8 52270 52272 52014 52064 53924 52016 53502
trk59 1 16 0.0 10485.8 52270 52272 52013 52072 53736 52018 53369
trk59 2 16 0.0 10486.0 52268 52272 52014 52077 53724 52016 53410
trk59 3 16 0.0 10485.8 52260 52264 52014 52088 53786 52018 53344
trk59 4 16 -0.0 10542.9 52020 52020 52011 52088 53848 51990 53146
trk59 5 16 0.0 10543.3 52018 52019 52012 52066 53940 51994 53058
trk59 6 16 -0.0 10542.7 52022 52023 52018 52062 53901 52005 52861
trk59 7 20 0.1 10090.3 49792 49808 49768 49772 54821 49746 50460
fg60ra0 0 16 0.0 10492.8 50890 50893 50644 50648 54096 50650 53467
fg60ra0 1 16 0.0 10492.7 50890 50892 50646 50647 53960 50650 53392
fg60ra0 2 16 0.0 10492.9 50889 50892 50646 50648 53991 50646 53484
fg60ra0 3 16 0.0 10493.5 50888 50891 50652 50645 53948 50649 53356
fg60ra0 4 16 -0.1 10548.8 50640 50640 50646 50640 53712 50636 51200
fg60ra0 5 16 -0.0 10549.0 50644 50645 50648 50646 53932 50638 51215
fg60ra0 6 16 -0.0 10548.4 50648 50648 50653 50647 53686 50650 51274
fg60ra0 7 20 0.5 10377.0 49800 49816 49778 49779 54844 49747 50460
fg60ra4 0 16 0.0 10492.6 50869 50872 50638 50620 53974 50624 53396
fg60ra4 1 16 0.0 10492.8 50874 50876 50641 50616 53895 50629 53318
fg60ra4 2 16 0.0 10492.1 50868 50870 50636 50620 53854 50622 53289
fg60ra4 3 16 0.0 10493.6 50870 50872 50643 50625 53839 50632 53216
fg60ra4 4 16 -0.0 10548.3 50630 50630 50644 50625 53774 50621 51314
fg60ra4 5 16 -0.0 10548.9 50627 50628 50641 50623 53898 50626 51404
fg60ra4 6 16 -0.0 10547.7 50626 50626 50638 50626 53765 50624 51462
fg60ra4 7 20 0.1 10378.2 49788 49812 49768 49769 54670 49744 50474
fg60rb0 0 16 0.0 10587.8 51336 51338 51086 51094 53830 51073 53352
fg60rb0 1 16 0.0 10587.7 51335 51338 51086 51094 53688 51066 53259
fg60rb0 2 16 0.0 10587.9 51336 51339 51087 51096 53766 51074 53335
fg60rb0 3 16 0.0 10587.6 51328 51331 51084 51092 53730 51075 53259
fg60rb0 4 16 0.0 10642.9 50986 50986 50982 50990 53644 50974 51740
fg60rb0 5 16 0.0 10642.9 51000 51000 50993 51018 53857 50980 51770
fg60rb0 6 16 0.0 10643.0 51083 51084 51085 51094 53846 51060 51861
fg60rb0 7 20 0.5 10377.6 49796 49810 49772 49772 54718 49744 50464
fg60rb4 0 16 0.0 10533.6 51080 51083 50831 50839 53908 50828 53376
fg60rb4 1 16 0.0 10533.8 51080 51084 50832 50840 53832 50830 53290
fg60rb4 2 16 0.0 10533.9 51080 51084 50834 50839 53788 50827 53305
fg60rb4 3 16 0.0 10533.8 51075 51078 50832 50838 53867 50819 53301
fg60rb4 4 16 0.0 10589.4 50834 50834 50832 50838 53806 50846 51766
fg60rb4 5 16 0.0 10589.9 50836 50836 50834 50838 53844 50849 51806
fg60rb4 6 16 0.0 10589.3 50836 50836 50831 50838 53858 50844 51862
fg60rb4 7 20 0.1 10375.5 49786 49806 49762 49768 54701 49740 50454
fg60rc4 0 16 0.0 10528.0 51046 51049 50804 50814 53876 50800 53376
fg60rc4 1 16 0.0 10528.0 51046 51048 50805 50817 53766 50800 53268
fg60rc4 2 16 0.0 10528.5 51048 51052 50806 50815 53714 50800 53241
fg60rc4 3 16 0.0 10528.7 51044 51046 50806 50813 53696 50796 53154
fg60rc4 4 16 0.0 10584.6 50802 50803 50804 50812 53753 50805 51572
fg60rc4 5 16 0.0 10584.5 50804 50804 50807 50810 53848 50810 51634
fg60rc4 6 16 0.0 10584.5 50804 50804 50804 50814 53924 50815 51702
fg60rc4 7 20 0.6 10376.8 49788 49808 49768 49766 54774 49740 50460
```

Despite greater waits for data at the consumer, the instrumented durations
on the main path fell. Group zero, first half interior steps, took 52014
cycles in trk59, 50644 in a0 and 50638 in a4. Group four saw a similar
decrease. This is roughly 2.6% fewer cycles in the central part of the
pair. Elapsed time in these bulk timing probes also depends on the clock,
which fell on the busier kernels. A full measurement needs to include that
effect and the independent products at the two ends.

### Timing without probes

Use the forward and reverse comparison, peak, spread and paired standard
error definitions in [separateflags.md](separateflags.md).

`RAND=626535 timeout -k3 177 /workspace/scope/rd46 18 16 0 troll12_0124563_8_0 pairfour_0124563_8_0 cr62a0_0124563_8_0 cr62a1_0124563_8_0 cr62a2_0124563_8_0 cr62a3_0124563_8_0 cr62a4_0124563_8_0 cr62a5_0124563_8_0 cr62b0_0124563_8_0 cr62b1_0124563_8_0 cr62b2_0124563_8_0 cr62b3_0124563_8_0 cr62b4_0124563_8_0 cr62b5_0124563_8_0 cr62c1_0124563_8_0 cr62c2_0124563_8_0 cr62c3_0124563_8_0 cr62c4_0124563_8_0 cr62c5_0124563_8_0 cr62d0_0124563_8_0 cr62d4_0124563_8_0 cr62e0_0124563_8_0 cr62e4_0124563_8_0`

506 samples, 1005.0 MHz, 308.56 W, 62 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cr62a2_0124563_8_0 | 1016.69 | 60.86 | 1.58 | +0.690 | 0.165 |
| cr62a1_0124563_8_0 | 1018.45 | 60.97 | 2.27 | +0.607 | 0.099 |
| cr62a3_0124563_8_0 | 1015.79 | 60.81 | 1.69 | +0.595 | 0.101 |
| cr62c5_0124563_8_0 | 1013.07 | 60.64 | 1.94 | +0.590 | 0.076 |
| cr62d4_0124563_8_0 | 1016.11 | 60.83 | 2.09 | +0.578 | 0.142 |
| cr62a5_0124563_8_0 | 1014.78 | 60.75 | 2.24 | +0.569 | 0.153 |
| cr62c1_0124563_8_0 | 1012.40 | 60.60 | 1.99 | +0.549 | 0.126 |
| cr62b0_0124563_8_0 | 1012.96 | 60.64 | 2.11 | +0.504 | 0.113 |
| cr62c4_0124563_8_0 | 1011.78 | 60.57 | 1.25 | +0.503 | 0.096 |
| cr62e0_0124563_8_0 | 1016.86 | 60.87 | 1.87 | +0.503 | 0.133 |
| cr62c3_0124563_8_0 | 1016.45 | 60.85 | 2.28 | +0.496 | 0.108 |
| cr62c2_0124563_8_0 | 1017.01 | 60.88 | 1.96 | +0.494 | 0.233 |
| cr62a4_0124563_8_0 | 1011.12 | 60.53 | 1.58 | +0.483 | 0.131 |
| cr62b3_0124563_8_0 | 1015.38 | 60.78 | 1.64 | +0.482 | 0.106 |
| cr62e4_0124563_8_0 | 1012.63 | 60.62 | 2.24 | +0.473 | 0.118 |
| cr62d0_0124563_8_0 | 1014.40 | 60.72 | 2.37 | +0.465 | 0.144 |
| cr62b2_0124563_8_0 | 1013.80 | 60.69 | 1.94 | +0.462 | 0.140 |
| cr62b5_0124563_8_0 | 1012.03 | 60.58 | 1.90 | +0.452 | 0.187 |
| cr62b1_0124563_8_0 | 1012.06 | 60.58 | 1.76 | +0.433 | 0.170 |
| cr62b4_0124563_8_0 | 1013.25 | 60.66 | 1.93 | +0.421 | 0.175 |
| cr62a0_0124563_8_0 | 1010.04 | 60.46 | 2.75 | +0.242 | 0.193 |
| troll12_0124563_8_0 | 1009.61 | 60.44 | 1.49 | +0.000 | 0.000 |
| pairfour_0124563_8_0 | 1010.22 | 60.47 | 2.10 | -0.114 | 0.087 |

`RAND=625533 timeout -k3 158 /workspace/scope/rd46 28 24 0 troll12_0124563_8_0 pairfour_0124563_8_0 cr62a2_0124563_8_0 cr62a1_0124563_8_0 cr62c5_0124563_8_0 cr62a3_0124563_8_0 cr62d4_0124563_8_0 cr62a5_0124563_8_0 cr62a4_0124563_8_0`

445 samples, 1005.0 MHz, 308.54 W, 62 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cr62a4_0124563_8_0 | 1014.09 | 60.71 | 2.25 | +0.419 | 0.144 |
| cr62a3_0124563_8_0 | 1013.32 | 60.66 | 2.13 | +0.405 | 0.091 |
| cr62c5_0124563_8_0 | 1014.47 | 60.73 | 2.48 | +0.338 | 0.206 |
| cr62a5_0124563_8_0 | 1012.85 | 60.63 | 3.08 | +0.320 | 0.116 |
| cr62a1_0124563_8_0 | 1012.95 | 60.64 | 2.13 | +0.313 | 0.145 |
| cr62a2_0124563_8_0 | 1010.92 | 60.52 | 2.91 | +0.261 | 0.154 |
| cr62d4_0124563_8_0 | 1012.43 | 60.61 | 2.69 | +0.232 | 0.134 |
| troll12_0124563_8_0 | 1010.38 | 60.48 | 1.52 | +0.000 | 0.000 |
| pairfour_0124563_8_0 | 1006.19 | 60.23 | 2.65 | -0.357 | 0.133 |

Keep the early return for a worker comparison. All seven repeated cases
beat troll12 on average. Among the changes with an extra wait after step
10, a2 won the initial test but was less convincing on repeat, while a4
gained 0.483%, SE 0.131, then 0.419%, SE 0.144. a3 was also positive in
both. The comparisons are of two products alone and cannot predict
promotion.
