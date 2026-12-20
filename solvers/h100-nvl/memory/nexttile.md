# Moving the next activation request

## Hypothesis before editing, 2026-12-19 UTC

The consumer in [the three-row grid](triples.md) issues the next transfer
at the start of its last 256-term step. This includes the global acquire
of the next row and the asynchronous proxy fence. It occurs before the
last eight WGMMA instructions in the transfer warpgroup. Earlier tests
changed publication relative to the epilogue, released memory earlier, or
changed [the 48-way counter](separateflags.md). Here try moving the
acquire and the first pair of activation transfers to after the same
group's last multiply has been committed. The other warpgroups can also
keep working until the release. Test at half step and full step, and
measure delaying only the acquire or moving the transfer on all odd steps.
Use the same 20-column intermediate and check the same assembly hazards.

The first input of a tile should still arrive before the following step's
wait on its response, and it still requires all previous releases. No
async operand descriptor or WGMMA instruction changes. The producer's
latency for its transfer and the consumer's first activation may differ,
so test both. At the observed 52000 cycles against about 49850
independently, a 500 cycle gain on the central steps could mean 0.75%
across the two products. Compare both ordinary and earlier paired
controls. Measure the actual issue warp's polling duration and first
transfer time in cycles to determine how much of this gap is exposed.

## Cases

Start from troll12. These cases move a request for the next pair of
128-column panels. As usual the first transfer is issued before the loop.
The step numbers are zero based. All deferred requests happen after both
commits, except for f which issues between the current-stage wait and the
first multiply. P is the producer and C is the consumer. The lag of four
makes the reader return at step 11.

| Module | Request issued during | Blocks |
|---|---|---|
| next61a | step 15 | C |
| next61c | step 15 | P and C |
| next61d | step 15 | P |
| next61e | odd steps | C |
| next61f | step 15, after wait | C |
| next61g | step 13, including wait for return | P |
| next61h | step 14, return check moved from request 14 to 15 | P |
| next61i | all steps | C |
| next61j | all steps | P and C |
| next61k | all steps | P |

Cases b and m with requests halfway through the tensor instructions at
step 15 received C7519 and were excluded. All other code compiled for
sm_90a using the [projection experiment](projectedpair.md) commands with
CUDA 12.8.93, no spills, stack, C7519 or suspected uniform-register
conflicts. The cooperative kernel used 160 to 166 registers.

Same NVL, hardware, driver, control and 0124563 placement as in
[separateflags.md](separateflags.md), measured immediately after those
experiments. Each check matched all 830472192 bytes on the initial input
and four additional inputs. The separate memcheck on all ten builds and
both controls agreed on two inputs, zero errors.

```
VERIFY=1 RAND=613104 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 troll12_0124563_8_0 next61a_0124563_8_0 next61c_0124563_8_0 next61d_0124563_8_0 next61e_0124563_8_0
VERIFY=1 RAND=616345 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 troll12_0124563_8_0 next61f_0124563_8_0 next61g_0124563_8_0 next61h_0124563_8_0 next61i_0124563_8_0 next61j_0124563_8_0 next61k_0124563_8_0
VERIFY=1 RAND=619804 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 troll12_0124563_8_0 next61a_0124563_8_0 next61c_0124563_8_0 next61d_0124563_8_0 next61e_0124563_8_0 next61f_0124563_8_0 next61g_0124563_8_0 next61h_0124563_8_0 next61i_0124563_8_0 next61j_0124563_8_0 next61k_0124563_8_0
```

Same columns, controls, timing method and SE units as in
[separateflags.md](separateflags.md).

`RAND=616761 timeout -k3 65 /workspace/scope/rd46 28 12 0 troll12_0124563_8_0 pairfour_0124563_8_0 next61a_0124563_8_0 next61c_0124563_8_0 next61d_0124563_8_0 next61e_0124563_8_0`

167 samples, 1020.0 MHz, 308.19 W, 60 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 988.35 | 59.17 | 2.95 | +0.000 | 0.000 |
| next61d_0124563_8_0 | 986.32 | 59.04 | 2.08 | -0.512 | 0.192 |
| next61c_0124563_8_0 | 981.09 | 58.73 | 3.17 | -0.853 | 0.337 |
| next61a_0124563_8_0 | 981.97 | 58.78 | 2.34 | -0.915 | 0.416 |
| pairfour_0124563_8_0 | 981.08 | 58.73 | 3.45 | -1.090 | 0.168 |
| next61e_0124563_8_0 | 970.62 | 58.10 | 3.60 | -2.059 | 0.340 |

`RAND=619342 timeout -k3 63 /workspace/scope/rd46 20 12 0 troll12_0124563_8_0 pairfour_0124563_8_0 next61f_0124563_8_0 next61g_0124563_8_0 next61h_0124563_8_0 next61i_0124563_8_0 next61j_0124563_8_0 next61k_0124563_8_0`

161 samples, 1035.0 MHz, 307.92 W, 60 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| next61f_0124563_8_0 | 1002.11 | 59.99 | 5.45 | +0.710 | 1.100 |
| next61h_0124563_8_0 | 993.11 | 59.45 | 4.24 | +0.422 | 0.837 |
| troll12_0124563_8_0 | 992.72 | 59.43 | 5.11 | +0.000 | 0.000 |
| next61g_0124563_8_0 | 984.94 | 58.96 | 6.43 | -0.322 | 0.628 |
| pairfour_0124563_8_0 | 981.16 | 58.73 | 3.83 | -0.612 | 0.676 |
| next61k_0124563_8_0 | 953.35 | 57.07 | 3.24 | -4.023 | 0.413 |
| next61j_0124563_8_0 | 940.68 | 56.31 | 3.60 | -4.383 | 0.565 |
| next61i_0124563_8_0 | 930.53 | 55.70 | 3.45 | -5.583 | 0.679 |

The 352-configuration graph comparison (every layout, ten modules and two
controls) passed both full activation checks.

```
args=(pairfour_0124563_8_0 troll12_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for i in a c d e f g h i j k; do args+=("next61${i}_${o}_8_0"); done
done
VERIFY=1 RAND=618479 timeout -k2 29 /workspace/scope/rd46 1 1 0 "${args[@]}"
```

All first-round changes lost. The second result for f and h has high
uncertainty and timer spreads up to 6.43%. Compare both with troll12
again. Diagnose current occupancy of the polling loop using clock
differences from the issuing lane. Count its acquire instructions in a
separate build, without storing to global memory during a retry. Bracket
transfer issue on just the request of interest in other builds. Test the
first request separately from the transfer just before producer reuse.

## Additional H100 NVL measurements

A fresh rental on an EPYC 9374F with an H100 NVL, 310 W, driver
595.112.07. First ran the untouched fdb2f20 worker with `REPS=1
UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u
/workspace/mirror.py orig`. KAT passed and the median on two measured
calls was 976.075 TOPS, 58.43% of peak. Spread 0.425%, median 982.5 MHz
and 308.02 W, maximum 46 C, mask 0x4, maximum 0.0097 CPU cores. The scan
`timeout -k3 62 /workspace/scope/weights8 10 6 615623 1 48 > data` picked
0124563 ten times out of ten.

wx61 measures intervals in the cooperative kernel. a measures the elected
issuer's wait for the other product, including the asynchronous proxy
fence. b adds a count of the acquire loads. c and d repeat b with next61f
and next61h. e, f and g start the clock before issue of the transfer with
that wait and take a second reading after the transfer instruction,
including the checks for shared memory availability. h, i, j and l measure
the full issue interval at requests 2, 12, 15 and 0 in troll12. k measures
from the start of the release operation through issue of the reduction by
thread zero, including some address arithmetic. It does not time the
visibility of the reduction at the other end. In the disassembly each
release contains MEMBAR.ALL.CTA, MEMBAR.ALL.GPU, ERRBAR, CGAERRBAR and
REDG.E.ADD.STRONG.GPU between the two clock reads. All tests store
durations to a separate buffer after taking the second reading.

The two fg60 probes follow [the previous procedure](separateflags.md). All
modules use the CUDA 12.8.93 build as above. The fourteen new diagnostic
builds used 160 to 167 registers without stack, spills, C7519 or suspected
uniform-register conflicts. For rd61 use `nvcc -O3 -std=c++17 -arch=sm_90a
-lineinfo -Xptxas=-v rd61.cu -L "$root/lib" --cudart shared -ldl -o
../bin128/rd61`. All twenty modules matched the independent reference in
all 830472192 bytes for the initial and four further inputs.

```
VERIFY=1 RAND=618234 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 troll12_0124563_8_0 next61f_0124563_8_0 next61h_0124563_8_0 wx61a_0124563_8_0 wx61b_0124563_8_0 wx61c_0124563_8_0 wx61d_0124563_8_0 wx61e_0124563_8_0 wx61f_0124563_8_0 wx61g_0124563_8_0 wx61h_0124563_8_0 wx61i_0124563_8_0 wx61j_0124563_8_0 wx61k_0124563_8_0 wx61l_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60nf_0124563_8_0 fg60nh_0124563_8_0
OBSERVE=1 RAND=617520 timeout -k3 48 /workspace/scope/rd61 12 6 0 wx61a_0124563_8_0 wx61b_0124563_8_0 wx61c_0124563_8_0 wx61d_0124563_8_0 wx61e_0124563_8_0 wx61f_0124563_8_0 wx61g_0124563_8_0 wx61h_0124563_8_0 wx61i_0124563_8_0 wx61j_0124563_8_0 wx61k_0124563_8_0 wx61l_0124563_8_0 >data
STAMPS=1 RAND=616422 timeout -k3 48 /workspace/scope/rd60 21 8 0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60nf_0124563_8_0 fg60nh_0124563_8_0 >data
```

Six recordings, each on the last launch of twelve. Drop the first and last
eight iterations. Each field is the median of six summary statistics.
Layer 0 is producing and 1 is consuming. Count, mean cycles, p10, median,
p90, p99, max, early and late mean, mean load count and percent requiring
a second load. The last two columns are populated only for b, c and d.

```
wx61a 0 8736.0 1905.071 1259.0 1978.0 2516.5 2937.5 3403.5 1894.0 1902.5 0.0 0.0
wx61a 1 8832.0 924.933 548.0 592.0 1698.0 2429.0 2746.5 916.0 916.0 0.0 0.0
wx61b 0 8736.0 1924.385 1444.0 2021.0 2456.5 2844.0 3310.0 1931.0 1920.0 4.575 99.834
wx61b 1 8832.0 808.353 568.0 604.0 1364.0 2092.0 2647.0 796.5 809.5 1.378 28.759
wx61c 0 8736.0 1987.871 1660.0 2015.5 2402.0 2817.5 3226.5 1967.5 1995.0 4.793 100.0
wx61c 1 8832.0 580.905 351.0 381.0 955.5 1658.0 2383.0 560.5 606.0 1.36 27.57
wx61d 0 8736.0 372.169 337.0 376.0 402.0 402.0 468.0 373.5 370.5 1.0 0.0
wx61d 1 8832.0 1371.976 1016.0 1287.0 1755.0 2348.0 2598.0 1375.0 1371.0 2.431 94.084
wx61e 0 11648.0 1802.916 671.0 2049.0 2482.0 2941.5 3472.5 1813.0 1807.5 0.0 0.0
wx61e 1 8832.0 1240.691 1024.0 1126.0 1717.5 2265.5 2839.5 1245.5 1237.5 0.0 0.0
wx61f 0 11648.0 2041.063 667.0 2365.0 2859.0 3311.5 3785.5 2019.0 2026.5 0.0 0.0
wx61f 1 8832.0 946.237 610.5 644.0 1795.0 2441.0 2758.5 895.5 945.0 0.0 0.0
wx61g 0 11648.0 925.009 224.0 988.0 1715.0 2090.5 2307.5 930.0 919.5 0.0 0.0
wx61g 1 8832.0 2662.157 1894.0 2765.5 3202.0 3540.0 3979.0 2661.5 2642.5 0.0 0.0
wx61h 0 11648.0 814.216 439.0 679.0 1456.0 1757.0 2348.0 817.5 811.5 0.0 0.0
wx61h 1 8832.0 677.922 508.0 760.0 870.0 1096.0 1396.5 677.5 677.0 0.0 0.0
wx61i 0 11648.0 640.263 435.0 675.0 843.0 1149.0 1469.0 641.5 639.0 0.0 0.0
wx61i 1 8832.0 653.883 508.0 760.0 764.0 936.0 1240.5 652.0 653.5 0.0 0.0
wx61j 0 11648.0 814.71 363.0 603.0 1721.5 2217.0 2874.5 812.5 814.5 0.0 0.0
wx61j 1 8832.0 608.081 443.0 660.0 682.5 834.5 974.5 607.0 608.5 0.0 0.0
wx61k 0 8736.0 1184.61 1008.5 1204.0 1322.0 1419.5 1537.0 1185.0 1184.0 0.0 0.0
wx61k 1 8832.0 1380.9 1255.5 1375.0 1512.5 1645.5 1835.0 1381.0 1380.0 0.0 0.0
wx61l 0 11648.0 504.986 368.0 384.0 624.0 1027.5 1713.5 506.0 504.0 0.0 0.0
wx61l 1 8832.0 1258.411 1040.0 1126.0 1726.5 2270.0 2733.0 1280.5 1246.0 0.0 0.0
```

Producer waits averaged about 1900 cycles. With a load counter they
retried 99.83% of the time. Changing the consumer as in f did little to
that fraction. Moving the producer's check to request 15 as in h left one
acquire and no retries, but the consumer retried 94% of the time. The long
wait moved between the two sides. Issuing the return notification took
about 1381 cycles, the forward notification 1185. Each series has its own
instructions and may change relative timing. The intervals overlap other
operations and cannot be summed as an estimate of lost time.

Step clocks as in [stationarysix.md](stationarysix.md). fg60nf is next61f
and fg60nh is next61h. Medians of eight runs.

```
beclock0 0 16 0.0 13515.2 49816 49817 49777 49829 53896 49786 50414
beclock0 1 16 0.0 13515.1 49818 49820 49786 49834 53974 49788 50432
beclock0 2 16 -0.0 13515.0 49816 49817 49778 49830 53986 49784 50414
beclock0 3 16 0.0 13522.2 49871 49872 49834 49896 53895 49837 50530
beclock0 4 16 -0.1 13516.3 49818 49819 49783 49819 54160 49782 50494
beclock0 5 16 -0.1 13516.4 49818 49819 49784 49818 54076 49779 50514
beclock0 6 16 0.0 13523.1 49892 49893 49856 49912 54046 49864 50556
beclock0 7 20 0.4 13523.3 49821 49904 49788 49821 54379 49776 50568
trk59 0 16 0.0 10593.6 52246 52250 52016 52012 53826 51984 53356
trk59 1 16 0.0 10593.6 52476 52478 52070 52270 53746 52114 53503
trk59 2 16 -0.0 10593.7 52350 52353 52070 52140 53824 52068 53382
trk59 3 16 -0.0 10593.6 52250 52253 52042 52012 53752 51986 53394
trk59 4 16 -0.1 10648.2 52012 52013 52042 52006 53857 51968 53175
trk59 5 16 -0.1 10649.3 52016 52016 52040 52022 53924 51980 52962
trk59 6 16 0.0 10647.6 52307 52308 52074 52356 53988 52118 53288
trk59 7 20 0.0 10203.8 49782 49818 49755 49769 54780 49742 50428
fg60nf 0 16 0.0 10625.9 52392 52394 52143 52172 54054 52146 53497
fg60nf 1 16 0.0 10625.9 52444 52448 52214 52270 53945 52202 53404
fg60nf 2 16 -0.0 10626.0 52442 52446 52213 52268 54084 52196 53539
fg60nf 3 16 -0.0 10625.9 52382 52386 52144 52166 54006 52142 53438
fg60nf 4 16 -0.1 10681.0 52147 52148 52139 52170 53913 52124 53245
fg60nf 5 16 -0.1 10681.4 52159 52159 52147 52184 53710 52138 53206
fg60nf 6 16 -0.0 10679.7 52204 52206 52216 52272 53805 52196 53118
fg60nf 7 20 0.5 10205.0 49782 49818 49754 49774 54874 49742 50394
fg60nh 0 16 0.0 10555.7 52503 52506 52289 52273 54914 52280 54024
fg60nh 1 16 0.0 10555.7 52577 52580 52370 52343 54905 52351 54118
fg60nh 2 16 -0.0 10555.9 52522 52526 52306 52299 54984 52283 54224
fg60nh 3 16 -0.0 10556.8 52507 52510 52302 52284 55013 52290 54314
fg60nh 4 16 -0.2 10611.0 52260 52260 52272 52284 53710 52287 53095
fg60nh 5 16 -0.2 10611.5 52254 52254 52262 52282 53876 52266 53176
fg60nh 6 16 -0.1 10610.5 52344 52345 52374 52357 53768 52350 53244
fg60nh 7 20 0.4 10136.1 49764 49816 49746 49738 54754 49722 50390
```

### Repeat without timing probes

`RAND=616166 timeout -k3 132 /workspace/scope/rd46 42 30 0 troll12_0124563_8_0 pairfour_0124563_8_0 next61f_0124563_8_0 next61h_0124563_8_0`

369 samples, 1020.0 MHz, 308.46 W, 60 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 1001.79 | 59.97 | 3.37 | +0.000 | 0.000 |
| next61h_0124563_8_0 | 1004.01 | 60.10 | 3.47 | -0.115 | 0.071 |
| next61f_0124563_8_0 | 1000.08 | 59.87 | 3.58 | -0.264 | 0.108 |
| pairfour_0124563_8_0 | 998.08 | 59.75 | 2.99 | -0.761 | 0.119 |

`VERIFY=1 RAND=611867 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 troll12_0124563_8_0 next61f_0124563_8_0 next61h_0124563_8_0 wx61a_0124563_8_0 wx61b_0124563_8_0 wx61c_0124563_8_0 wx61d_0124563_8_0 wx61e_0124563_8_0 wx61f_0124563_8_0 wx61g_0124563_8_0 wx61h_0124563_8_0 wx61i_0124563_8_0 wx61j_0124563_8_0 wx61k_0124563_8_0 wx61l_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60nf_0124563_8_0 fg60nh_0124563_8_0`

Both full-buffer comparisons agreed across all 20 builds under memcheck
with no errors. Reverted. In the 15 paired observations on new inputs both
changes lost against troll12. The two issue shifts did not improve the
average duration of the interior steps in the instrumented measurements
either.
