# Per-column notification words for the middle pair

## Hypothesis before editing, 2026-12-19 UTC

The timing probes for [stationarysix.md](stationarysix.md) give 51952 to
52027 cycles per interior step of group 4 of the retained middle pair on a
310 W NVL and 52826 to 52886 on the SXM. The independent kernel takes
about 49820 cycles on the NVL and 50300 on the SXM. Some of this
difference may be the delay of 48 global release increments to the same
aligned word at the end of each write, followed by 16 readers polling it
and 16 returns to one other aligned word. The energy cost of the atomic
updates could matter even for waits hidden behind other computation.

Keep the selected 20-column [intermediate layout](rollingcolumns.md), with
all 16 columns required before the first transfer. In separate probes use
a different aligned word per notifying warpgroup, or a single one per
block after its CTA barrier, or one per returning reader. Replace addition
by a release store. One warp in each CTA polls all of the required words
with device-scope acquire operations and exchanges the result with a full
warp barrier before the elected lane's asynchronous proxy fence. This
changes neither row coverage nor the moment a slot can be reused. Try
polling with all 32 lanes versus just the relevant lanes, and compare with
acquiring one word after 16 or 48 release additions. Check correctness of
every use of a shared signal address and inspect generated code for
serialization and uniform-register collisions.

If the arbitration and traffic are on the critical path, aim to remove 300
to 600 cycles of the measured extra time. This would give 0.4 to 0.9% on
two products at fixed clock. Include the cost of clearing the larger
scratch area. Risks include extra address calculations, demand for uniform
registers, more global load traffic and lack of useful overlap between
publications.

### Timing plan

Retain the clock and global timer probes for the established middle pair,
measuring from immediately before the first transfer to the end of each
epilogue for every iteration. Move the marks out of the expanded signal
storage and start them at word 98304 in the work buffer. Even the padded
64-word publication stride plus 16 feedback words uses fewer than 98304
words. Compare the direct store versions for both directions together with
the original protocol, each change separately, and one relaxed polling
version with a standalone acquire-release fence after all votes agree. Use
these clock diagnostics only to explain results from separate
uninstrumented builds.

### Implementation and build

The address test runs over 35 layouts, enforcing one publisher per
unshared word, the needed number of readers, the initial and final wave
exceptions, every retained panel, the column assignment shared by the
epilogue and reader, and the same dependency graph as
[rollingcolumns.md](rollingcolumns.md). The host command `g++ -std=c++17
-O3 -Wall -Wextra -I "$src" links60a.cpp -o links60a && ./links60a` passed
1182720 output tiles, 18923520 transfers and 5376000 peer checks. The
extra check visited the flag indices for all 12 builds on all 35 layouts.

Case fc60a uses one word per warpgroup and return. b has one word per CTA
and return. c replaces only the return with stores. d has three words per
producing CTA and the old return counter. e has one word per producing CTA
and the old return counter. f predicates the 16 surplus lanes instead of
duplicating the read. g has the whole warp perform the global asynchronous
proxy fence. h and i use relaxed polling followed by a device-scope
acquire-release fence in a and b. j pads the 48-word set of flags to 64
words. k applies the predicate change in c. m uses a single publishing add
per CTA after a CTA barrier and the separate return flags in c.

The twelve sm_90a modules using CUDA 12.8.93 compiled with the [same
flags](projectedpair.md) and 160 or 161 registers. No stack, spills, C7519
or candidates in the [uniform register check](handoff.md).

The cooperative kernels in a, b and h have two strong global store sites
and two warp votes in the static instruction stream. The device memory
barrier count remained at six for a and b. The standalone fence in h led
to two more on this compiler. The fg60 instrumented builds for a, b, c, d
and h also had 160 or 161 registers, no spills, stack, serialization or
suspected uniform register overlap. Use `nvcc -O3 -std=c++17 -arch=sm_90a
-lineinfo -Xptxas=-v rd60.cu -L "$root/lib" --cudart shared -ldl -o
../bin128/rd60` for the diagnostic driver.

## Results on NVL

EPYC 9374F and H100 NVL at the standard provider limit of 310 W, driver
595.112.07. First ran the original fdb2f20 worker with `REPS=1
UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u
/workspace/mirror.py orig`. Median over two calls 975.655 TOPS or 58.40%
of peak, 0.514% spread, median 960 MHz, 308.33 W, maximum 50 C, mask 0x4
and maximum 0.0097 CPU cores. The scan `timeout -k3 62
/workspace/scope/weights8 10 6 605439 1 48 > data` picked 0124563 in all
ten passes. The initial result and five more comparisons with fresh inputs
matched in all 830472192 bytes for every control and experimental build.

`VERIFY=1 RAND=605389 timeout -k2 27 /workspace/scope/rd46 1 5 0 pairfour_0124563_8_0 troll12_0124563_8_0 fc60a_0124563_8_0 fc60b_0124563_8_0 fc60c_0124563_8_0 fc60d_0124563_8_0 fc60e_0124563_8_0 fc60f_0124563_8_0 fc60g_0124563_8_0 fc60h_0124563_8_0 fc60i_0124563_8_0 fc60j_0124563_8_0 fc60k_0124563_8_0 fc60m_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60a_0124563_8_0 fg60b_0124563_8_0 fg60c_0124563_8_0 fg60d_0124563_8_0 fg60h_0124563_8_0`

### Clock samples

`STAMPS=1 RAND=607779 timeout -k3 48 /workspace/scope/rd60 18 6 0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60a_0124563_8_0 fg60b_0124563_8_0 fg60c_0124563_8_0 fg60d_0124563_8_0 fg60h_0124563_8_0 >data`

Fields and the two controls beclock0 and trk59 are as in
[stationarysix.md](stationarysix.md). The measured interval in the paired
cases is just the central kernel, excluding the two ordinary launches at
either end. Medians of the six recorded runs.

```
beclock0 0 16 0.0 13958.3 49818 49818 49786 49828 53874 49786 50407
beclock0 1 16 0.0 13958.3 49818 49818 49784 49828 53924 49786 50396
beclock0 2 16 -0.0 13958.4 49818 49818 49784 49828 53972 49786 50426
beclock0 3 16 0.0 13966.5 49859 49860 49825 49874 53880 49828 50524
beclock0 4 16 -0.1 13971.0 49864 49864 49838 49862 54133 49832 50503
beclock0 5 16 -0.1 13971.0 49864 49864 49839 49860 54048 49824 50526
beclock0 6 16 0.0 13972.2 49891 49892 49861 49896 54026 49864 50507
beclock0 7 20 0.4 13972.2 49860 49908 49835 49853 54354 49822 50587
trk59 0 16 0.0 10472.6 52214 52216 51962 52001 53850 51968 53310
trk59 1 16 0.0 10472.6 52826 52828 52588 52606 53749 52584 53556
trk59 2 16 -0.0 10472.6 52536 52540 52305 52318 53818 52295 53372
trk59 3 16 -0.0 10472.6 51726 51728 51472 51506 53806 51482 53354
trk59 4 16 -0.1 10526.5 51918 51918 51911 51952 53796 51900 52724
trk59 5 16 -0.1 10527.9 52056 52056 52063 52077 53882 52036 52958
trk59 6 16 0.0 10525.3 52724 52724 52732 52752 53826 52766 53688
trk59 7 20 0.1 10184.7 49800 49843 49766 49784 54698 49757 50410
fg60a 0 16 0.0 10449.0 52144 52148 51894 51950 53842 51879 53320
fg60a 1 16 0.0 10448.8 52528 52531 52289 52322 53912 52265 53639
fg60a 2 16 -0.0 10449.2 52378 52382 52138 52170 53891 52121 53387
fg60a 3 16 -0.1 10449.0 51898 51900 51626 51704 53796 51628 53222
fg60a 4 16 -0.2 10503.2 51872 51873 51862 51924 53894 51829 52892
fg60a 5 16 -0.2 10503.8 51962 51964 51946 51998 54070 51926 53076
fg60a 6 16 -0.1 10501.8 52349 52349 52350 52396 54094 52366 53452
fg60a 7 20 0.5 10184.1 49792 49818 49758 49782 54869 49750 50444
fg60b 0 16 0.0 10702.4 52226 52228 51988 51990 53550 51970 53372
fg60b 1 16 0.0 10702.3 52279 52281 52065 52058 53476 52008 53361
fg60b 2 16 -0.0 10702.5 52280 52282 52066 52058 53526 52018 53327
fg60b 3 16 -0.0 10702.4 52219 52221 51990 51992 53532 51970 53306
fg60b 4 16 -0.1 10759.4 51981 51982 51992 51992 53938 51948 53090
fg60b 5 16 -0.1 10759.9 51998 51999 52022 52018 54044 51982 53008
fg60b 6 16 -0.1 10758.8 52032 52033 52066 52062 54012 52017 52988
fg60b 7 20 0.1 10363.9 49770 49810 49755 49752 54655 49729 50412
fg60c 0 16 0.0 10695.7 52192 52196 51946 51970 53928 51955 53476
fg60c 1 16 0.0 10695.5 52528 52530 52287 52310 53808 52290 53554
fg60c 2 16 -0.0 10695.6 52386 52390 52146 52166 53820 52144 53314
fg60c 3 16 -0.0 10695.7 51926 51930 51688 51698 53776 51674 53286
fg60c 4 16 -0.1 10752.4 51906 51907 51910 51922 53760 51883 52746
fg60c 5 16 -0.1 10752.9 52018 52018 52020 52048 53780 51997 52906
fg60c 6 16 0.0 10751.7 52351 52352 52362 52378 53706 52365 53188
fg60c 7 20 0.4 10362.0 49790 49824 49756 49778 54867 49743 50422
fg60d 0 16 0.0 10711.0 52233 52236 51995 52026 54022 51980 53726
fg60d 1 16 0.0 10711.1 52816 52819 52302 52618 53976 52306 53700
fg60d 2 16 -0.0 10711.3 52536 52538 52168 52323 53988 52169 53620
fg60d 3 16 -0.0 10711.0 51976 51978 51741 51764 54040 51718 53608
fg60d 4 16 -0.1 10768.1 51956 51956 51962 51992 53809 51928 53165
fg60d 5 16 -0.1 10768.4 52049 52050 52033 52086 53918 52015 53229
fg60d 6 16 -0.1 10767.5 52730 52731 52386 52764 53790 52434 53930
fg60d 7 20 0.1 10360.4 49786 49802 49760 49774 54558 49744 50398
fg60h 0 16 0.0 10523.5 52624 52627 52410 52394 53964 52362 53568
fg60h 1 16 0.0 10523.5 52773 52775 52524 52596 53952 52528 53792
fg60h 2 16 -0.0 10523.7 52771 52774 52521 52594 54068 52520 53714
fg60h 3 16 -0.0 10523.5 52620 52622 52413 52395 53957 52363 53616
fg60h 4 16 -0.1 10577.1 52366 52367 52401 52378 53992 52360 53470
fg60h 5 16 -0.1 10577.8 52376 52377 52406 52420 53934 52368 53478
fg60h 6 16 -0.0 10576.7 52522 52523 52520 52590 54044 52517 53648
fg60h 7 20 0.5 10176.6 49792 49816 49762 49770 54832 49744 50430
```

Group 4 averaged 51911 and 51952 cycles for the two interior intervals in
trk59. In fg60a this became 51862 and 51924. The relaxed version fg60h
took 52401 and 52378. No change recovered 300 cycles on that group.

### Uninstrumented event times

Median TOPS, percent of 1670.5 peak, range as percent of median and mean
percent change of consecutive forward and reverse pairs relative to
troll12. SE in percentage points. CPU not sampled in the kernel tests. All
numbers from development hardware.

`RAND=608039 timeout -k3 135 /workspace/scope/rd46 22 16 0 troll12_0124563_8_0 pairfour_0124563_8_0 fc60a_0124563_8_0 fc60b_0124563_8_0 fc60c_0124563_8_0 fc60d_0124563_8_0 fc60e_0124563_8_0 fc60f_0124563_8_0 fc60g_0124563_8_0 fc60h_0124563_8_0 fc60i_0124563_8_0 fc60j_0124563_8_0 fc60k_0124563_8_0 fc60m_0124563_8_0`

385 samples, 1005.0 MHz, 308.66 W, 61 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fc60c_0124563_8_0 | 988.61 | 59.18 | 2.27 | +0.094 | 0.121 |
| fc60j_0124563_8_0 | 988.38 | 59.17 | 3.51 | +0.090 | 0.102 |
| fc60g_0124563_8_0 | 988.66 | 59.18 | 2.30 | +0.057 | 0.067 |
| fc60k_0124563_8_0 | 987.57 | 59.12 | 3.90 | +0.043 | 0.124 |
| fc60i_0124563_8_0 | 987.49 | 59.11 | 2.70 | +0.018 | 0.067 |
| troll12_0124563_8_0 | 986.27 | 59.04 | 2.90 | +0.000 | 0.000 |
| fc60e_0124563_8_0 | 987.71 | 59.13 | 2.41 | -0.033 | 0.103 |
| fc60d_0124563_8_0 | 990.00 | 59.26 | 2.43 | -0.034 | 0.143 |
| fc60m_0124563_8_0 | 987.50 | 59.11 | 2.27 | -0.042 | 0.101 |
| fc60a_0124563_8_0 | 988.75 | 59.19 | 2.72 | -0.055 | 0.106 |
| fc60b_0124563_8_0 | 986.94 | 59.08 | 2.82 | -0.084 | 0.068 |
| fc60f_0124563_8_0 | 987.33 | 59.10 | 2.12 | -0.093 | 0.088 |
| fc60h_0124563_8_0 | 986.71 | 59.07 | 2.59 | -0.164 | 0.146 |
| pairfour_0124563_8_0 | 980.72 | 58.71 | 3.37 | -0.815 | 0.078 |

Memcheck reported no errors. All twelve modules tested on every layout
passed, 422 configurations including the two controls. The first four
variants in the table had positive deltas smaller than their standard
errors. Repeat these four in a new run.

```
VERIFY=1 RAND=604863 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 troll12_0124563_8_0 fc60a_0124563_8_0 fc60b_0124563_8_0 fc60c_0124563_8_0 fc60d_0124563_8_0 fc60e_0124563_8_0 fc60f_0124563_8_0 fc60g_0124563_8_0 fc60h_0124563_8_0 fc60i_0124563_8_0 fc60j_0124563_8_0 fc60k_0124563_8_0 fc60m_0124563_8_0 beclock0_0124563_8_0 trk59_0124563_8_0 fg60a_0124563_8_0 fg60b_0124563_8_0 fg60c_0124563_8_0 fg60d_0124563_8_0 fg60h_0124563_8_0
args=(pairfour_0124563_8_0 troll12_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for i in a b c d e f g h i j k m; do args+=("fc60${i}_${o}_8_0"); done
done
VERIFY=1 RAND=601907 timeout -k2 52 /workspace/scope/rd46 1 1 0 "${args[@]}"
```

`RAND=601137 timeout -k3 87 /workspace/scope/rd46 28 18 0 troll12_0124563_8_0 fc60c_0124563_8_0 fc60j_0124563_8_0 fc60g_0124563_8_0 fc60k_0124563_8_0 pairfour_0124563_8_0`

235 samples, 1020.0 MHz, 308.25 W, 62 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 991.37 | 59.35 | 4.11 | +0.000 | 0.000 |
| fc60j_0124563_8_0 | 992.22 | 59.40 | 4.87 | -0.096 | 0.327 |
| fc60g_0124563_8_0 | 993.65 | 59.48 | 4.90 | -0.101 | 0.257 |
| fc60c_0124563_8_0 | 994.97 | 59.56 | 5.45 | -0.245 | 0.414 |
| fc60k_0124563_8_0 | 991.85 | 59.37 | 4.89 | -0.246 | 0.268 |
| pairfour_0124563_8_0 | 988.75 | 59.19 | 5.61 | -0.606 | 0.250 |

Reverted. The largest initial gain was +0.094%, SE 0.121, for the change
in return notification alone. All four positive changes that were repeated
lost in the second test, with magnitude smaller than the standard errors.
These measurements do not support removing either counter.
