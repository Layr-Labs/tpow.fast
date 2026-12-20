# Three sets of credits in the embedding pipeline

## Hypothesis before edits, 2026-12-19 UTC

The original [combined opening pair](embeddingpair.md) lost at least
0.842% in direct launches. Two versions timed out in graphs. The later
[read timing](returntiming.md) and [write timing](latepublish.md)
experiments found two different ways to overlap the cost of the same
communication pattern in layers 2 and 3. Check how they apply to the first
two layers, where the supplier of the embedding and the consumers of layer
1 require separate return paths.

Test the four-band version first. With two producer pairs this permits two
independent waves of activation input. In the two kinds of second-layer
readers, wait on the final required global read and return the storage
after both commits of the preceding step. The first layer can likewise
return the input to the embedding on step 14. For publication of its own
work move the release into step zero of its following tile. Each original
row that was published must still be published, especially at the gaps in
the third rank and at the end of the fast ranks. Try the original two
complete slots per fast reader rank and 20 sliding slots. A 1500 cycle
saving on the central steps would reduce time for this pair by roughly 2%.
Check the full order of operations, branch reconvergence around wait loops
and both direct and graph runs. Leave out any variant with a hang or a
mismatch.

## Host model and builds

Use fepr0 for independent products. fepr4 is the earlier combined pair
with four embedding bands. Variant a keeps those bands and has thread 128
wait for the remaining read and send the return, with a producer signal in
the first step of the subsequent tile. Variant p uses thread 256 and h one
signal per block, aggregating the three warpgroups. Variant d leaves the
producer barrier after the epilogue. Letter x keeps the original return to
embedding, y the original return to layer one, r both original returns.
Letter c keeps the original publication. Variants l, n and b use a rolling
20-slot layout instead of 32 for the fast consumer ranks, otherwise as a,
h and p. Letter m uses six bands instead of four.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos72.cpp -o pos72 && ./pos72
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" links72.cpp -o links72 && ./links72
python3 ../poll55.py eb72*.sass
```

All three distinct layouts passed the 35 placements. Checked 3548160
tiles, 56770560 transfers and 35280000 peer checks. The independent graph
for order 0124356 now includes the two embedding producer pairs, 32-reader
returns, the complete issue and retirement orders and the repeated
four-step references on the third rank. Checked 83870800 nodes over 13
graphs with 156603034 edges, all acyclic. As in
[embeddingpair.md](embeddingpair.md), compiled the twelve modules as
shared libraries on CUDA 12.8.93. All have 162 registers in co_pair except
b and l with 168. No spills, C751 warnings or suspect uniform-register
overlaps in the yield loops. This check alone does not exclude other
causes of stalls.

## Whole second activation tests

H100 NVL at the provider default of 310 W, driver 595.112.07, Xeon
Platinum 8452Y. The baseline was [measured first](releaseworker.md) and
[the placement search](projectionrelease.md) selected 4012536 ten times
out of ten. CUDA 12.8.93. All fourteen builds matched the independent
product on the first input and eight additional comparisons, then again
with memcheck on two inputs. The 421 configurations in the ordering test
covered 35 placements of each new module plus the independent reference,
with two inputs. Each comparison covers the full 830472192-byte result.
Memcheck reported no errors.

```
VERIFY=1 DIRECT=1 RAND=726745 timeout -k2 22 /workspace/scope/rd55 1 8 0 fepr0_4012536_8_0 fepr4_4012536_8_0 eb72a_4012536_8_0 eb72p_4012536_8_0 eb72h_4012536_8_0 eb72d_4012536_8_0 eb72x_4012536_8_0 eb72y_4012536_8_0 eb72c_4012536_8_0 eb72r_4012536_8_0 eb72l_4012536_8_0 eb72n_4012536_8_0 eb72b_4012536_8_0 eb72m_4012536_8_0
VERIFY=1 DIRECT=1 RAND=725862 timeout -k2 39 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd55 1 1 0 fepr0_4012536_8_0 fepr4_4012536_8_0 eb72a_4012536_8_0 eb72p_4012536_8_0 eb72h_4012536_8_0 eb72d_4012536_8_0 eb72x_4012536_8_0 eb72y_4012536_8_0 eb72c_4012536_8_0 eb72r_4012536_8_0 eb72l_4012536_8_0 eb72n_4012536_8_0 eb72b_4012536_8_0 eb72m_4012536_8_0
mods="eb72a eb72p eb72h eb72d eb72x eb72y eb72c eb72r eb72l eb72n eb72b eb72m"
orders="0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356"
args="fepr0_4012536_8_0"
for o in $orders; do
    for m in $mods; do
        args="$args ${m}_${o}_8_0"
    done
done
VERIFY=1 DIRECT=1 RAND=727340 timeout -k2 58 /workspace/scope/rd55 1 1 0 $args
```

Direct timing followed by validation with CUDA graphs. Table columns
report median effective rate of the embedding and two products, percent of
1670.5 peak, range divided by median, mean change in consecutive forward
and reverse pairs relative to fepr0, and standard error in percentage
points. CPU and official telemetry were unavailable for these isolated
kernels.

`DIRECT=1 RAND=723870 timeout -k3 87 /workspace/scope/rd55 17 12 0 fepr0_4012536_8_0 fepr4_4012536_8_0 eb72a_4012536_8_0 eb72p_4012536_8_0 eb72h_4012536_8_0 eb72d_4012536_8_0 eb72x_4012536_8_0 eb72y_4012536_8_0 eb72c_4012536_8_0 eb72r_4012536_8_0 eb72l_4012536_8_0 eb72n_4012536_8_0 eb72b_4012536_8_0 eb72m_4012536_8_0`

232 samples, 1050.0 MHz, 308.11 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| eb72h_4012536_8_0 | 1006.46 | 60.25 | 2.51 | +0.458 | 0.303 |
| eb72l_4012536_8_0 | 1007.71 | 60.32 | 1.17 | +0.456 | 0.234 |
| eb72a_4012536_8_0 | 1005.86 | 60.21 | 1.15 | +0.320 | 0.262 |
| eb72b_4012536_8_0 | 1005.01 | 60.16 | 0.55 | +0.302 | 0.164 |
| eb72n_4012536_8_0 | 1004.89 | 60.15 | 1.15 | +0.198 | 0.201 |
| fepr4_4012536_8_0 | 1001.05 | 59.92 | 2.83 | +0.187 | 0.408 |
| eb72p_4012536_8_0 | 1004.31 | 60.12 | 1.10 | +0.178 | 0.259 |
| eb72c_4012536_8_0 | 1003.87 | 60.09 | 2.14 | +0.121 | 0.273 |
| fepr0_4012536_8_0 | 1003.18 | 60.05 | 2.07 | +0.000 | 0.000 |
| eb72x_4012536_8_0 | 1002.00 | 59.98 | 0.68 | -0.029 | 0.192 |
| eb72d_4012536_8_0 | 1000.90 | 59.92 | 0.88 | -0.121 | 0.193 |
| eb72y_4012536_8_0 | 1001.31 | 59.94 | 1.32 | -0.147 | 0.172 |
| eb72r_4012536_8_0 | 1000.96 | 59.92 | 1.00 | -0.159 | 0.245 |
| eb72m_4012536_8_0 | 986.83 | 59.07 | 0.99 | -1.528 | 0.108 |

The 12 new versions all matched fepr0 in a CUDA graph on the first input
and 21 further comparisons at the selected layout. For h, l, a, b and n
also compared all 35 layouts on the first input and three additional
inputs. No stalls or mismatches in these tests.

```
VERIFY=1 RAND=722741 timeout -k2 19 /workspace/scope/rd55 1 21 0 fepr0_4012536_8_0 eb72a_4012536_8_0 eb72p_4012536_8_0 eb72h_4012536_8_0 eb72d_4012536_8_0 eb72x_4012536_8_0 eb72y_4012536_8_0 eb72c_4012536_8_0 eb72r_4012536_8_0 eb72l_4012536_8_0 eb72n_4012536_8_0 eb72b_4012536_8_0 eb72m_4012536_8_0
args="fepr0_4012536_8_0"
for o in $orders; do
    for m in eb72h eb72l eb72a eb72b eb72n; do
        args="$args ${m}_${o}_8_0"
    done
done
VERIFY=1 RAND=720731 timeout -k2 33 /workspace/scope/rd55 1 3 0 $args
```

## Long graph run

`RAND=729560 timeout -k3 106 /workspace/scope/rd55 27 24 0 fepr0_4012536_8_0 eb72h_4012536_8_0 eb72l_4012536_8_0 eb72a_4012536_8_0 eb72b_4012536_8_0 eb72n_4012536_8_0`

314 samples, 1035.0 MHz, 305.43 W, 53 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| eb72n_4012536_8_0 | 1008.76 | 60.39 | 9.01 | +48.522 | 0.802 |
| eb72a_4012536_8_0 | 994.66 | 59.54 | 8.22 | +46.820 | 0.801 |
| eb72b_4012536_8_0 | 1007.29 | 60.30 | 11.54 | +46.718 | 1.276 |
| eb72l_4012536_8_0 | 996.22 | 59.64 | 8.62 | +46.234 | 0.974 |
| eb72h_4012536_8_0 | 989.68 | 59.24 | 9.72 | +45.204 | 0.596 |
| fepr0_4012536_8_0 | 682.05 | 40.83 | 4.37 | +0.000 | 0.000 |

Discard the change estimates in this table. The control fell from 1003.18
TOPS in direct launches to 682.05 TOPS, while the variants stayed near
1000. This slowdown is too large to treat as an intrinsic saving on the
embedding. The reference requires three concurrent grids in its final
layer. A fully serialized grid could add more than six milliseconds. Use
block timestamps on the same invocation pattern in both direct and graph
runs to check, including the 112 main, eight middle and twelve side
blocks. Also verify the actual worker and inspect any dependence on the
selected placement before using a timing to change the worker.

## Why the control slowed down

On the second device, a 700 W H100 SXM with Xeon Platinum 8480+ and driver
595.112.13, the reference worker ran first as documented in
[releaseworker.md](releaseworker.md). CUDA 12.8.93, no clock or power
adjustments. Compiled the timestamp variants as in
[embeddingpair.md](embeddingpair.md). Use fetime0 for the earlier
independent control, et72a, h, n, l for the changed opening schedules. The
placement selector favored 0412563 ten times out of ten. Also check
4012536 to reproduce the NVL invocation. The instrumented builds matched
the independent control on four inputs.

```
timeout -k3 62 /workspace/scope/weights8 10 6 724569 1 48 > data
VERIFY=1 RAND=723912 timeout -k2 18 /workspace/scope/rd55 1 3 0 fepr0_4012536_8_0 fetime0_4012536_8_0 et72a_4012536_8_0 et72h_4012536_8_0 et72n_4012536_8_0 et72l_4012536_8_0
STAMPS=1 RAND=725396 timeout -k2 44 /workspace/scope/rd55 10 8 0 fetime0_4012536_8_0 et72a_4012536_8_0 et72h_4012536_8_0 et72n_4012536_8_0 et72l_4012536_8_0 >data
DIRECT=1 STAMPS=1 RAND=726829 timeout -k2 44 /workspace/scope/rd55 10 8 0 fetime0_4012536_8_0 et72a_4012536_8_0 et72h_4012536_8_0 et72n_4012536_8_0 et72l_4012536_8_0 >data
STAMPS=1 RAND=723887 timeout -k2 44 /workspace/scope/rd55 9 7 0 fetime0_0412563_8_0 et72a_0412563_8_0 et72h_0412563_8_0 et72n_0412563_8_0 et72l_0412563_8_0 >data
DIRECT=1 STAMPS=1 RAND=723887 timeout -k2 44 /workspace/scope/rd55 9 7 0 fetime0_0412563_8_0 et72a_0412563_8_0 et72h_0412563_8_0 et72n_0412563_8_0 et72l_0412563_8_0 >data
```

The relevant times are for the three groups of the independent second
product. Group zero has 112 blocks, group one eight, group two twelve.
Start and end are medians in ms relative to block zero in the first
product. Cycles are the median of the means over blocks. Compare captured
g and direct d on the two layouts.

| Test | Group | Repeats | Start | End | Cycles | MHz |
|---|---:|---:|---:|---:|---:|---:|
| q72sg | 0 | 8 | 3.921 | 7.425 | 6414948 | 1830 |
| q72sg | 1 | 8 | 7.429 | 10.897 | 6348601 | 1830 |
| q72sg | 2 | 8 | 10.901 | 14.374 | 6355598 | 1830 |
| q72sd | 0 | 8 | 4.300 | 8.165 | 6401664 | 1660 |
| q72sd | 1 | 8 | 4.304 | 8.150 | 6389011 | 1660 |
| q72sd | 2 | 8 | 4.307 | 8.169 | 6393937 | 1660 |
| q72slg | 0 | 7 | 3.916 | 7.395 | 6409339 | 1842 |
| q72slg | 1 | 7 | 7.399 | 10.848 | 6349442 | 1841 |
| q72slg | 2 | 7 | 10.851 | 14.309 | 6354817 | 1840 |
| q72sld | 0 | 7 | 4.267 | 8.120 | 6406359 | 1664 |
| q72sld | 1 | 7 | 4.272 | 8.116 | 6398927 | 1664 |
| q72sld | 2 | 7 | 4.275 | 8.120 | 6395879 | 1664 |

All three groups ran sequentially in the graph on both layouts. In direct
launches they ran concurrently. This explains the large apparent gain in
this probe on the SXM and is consistent with the earlier NVL anomaly. The
worker already excludes the first product from the graph to preserve this
overlap. Use direct launches to compare the suggestions. The following
tables use the 1979 TOPS nominal peak for this device. The graph
comparison is included only to show the size of the artifact.

`DIRECT=1 RAND=723988 timeout -k3 59 /workspace/scope/rd55 19 16 0 fepr0_4012536_8_0 eb72h_4012536_8_0 eb72l_4012536_8_0 eb72a_4012536_8_0 eb72b_4012536_8_0 eb72n_4012536_8_0`

92 samples, 1605.0 MHz, 697.72 W, 69 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_4012536_8_0 | 1629.36 | 82.33 | 3.55 | +0.000 | 0.000 |
| eb72l_4012536_8_0 | 1598.85 | 80.79 | 4.24 | -1.969 | 0.201 |
| eb72h_4012536_8_0 | 1589.25 | 80.31 | 5.10 | -2.425 | 0.368 |
| eb72a_4012536_8_0 | 1587.16 | 80.20 | 5.55 | -2.549 | 0.549 |
| eb72b_4012536_8_0 | 1582.08 | 79.94 | 6.28 | -3.620 | 0.729 |
| eb72n_4012536_8_0 | 1581.52 | 79.92 | 5.16 | -3.679 | 0.578 |

`RAND=723988 timeout -k3 59 /workspace/scope/rd55 19 16 0 fepr0_4012536_8_0 eb72h_4012536_8_0 eb72l_4012536_8_0 eb72a_4012536_8_0 eb72b_4012536_8_0 eb72n_4012536_8_0`

102 samples, 1672.5 MHz, 685.24 W, 72 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| eb72b_4012536_8_0 | 1644.30 | 83.09 | 12.92 | +74.150 | 0.952 |
| eb72a_4012536_8_0 | 1628.35 | 82.28 | 7.36 | +73.143 | 0.949 |
| eb72l_4012536_8_0 | 1626.60 | 82.19 | 10.83 | +72.869 | 1.311 |
| eb72n_4012536_8_0 | 1620.68 | 81.89 | 11.97 | +71.264 | 2.180 |
| eb72h_4012536_8_0 | 1609.51 | 81.33 | 12.64 | +69.939 | 1.876 |
| fepr0_4012536_8_0 | 937.15 | 47.35 | 4.42 | +0.000 | 0.000 |

`DIRECT=1 RAND=726427 timeout -k3 96 /workspace/scope/rd55 26 22 0 fepr0_0412563_8_0 eb72h_0412563_8_0 eb72l_0412563_8_0 eb72a_0412563_8_0 eb72b_0412563_8_0 eb72n_0412563_8_0`

163 samples, 1620.0 MHz, 697.98 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_0412563_8_0 | 1637.91 | 82.76 | 4.46 | +0.000 | 0.000 |
| eb72l_0412563_8_0 | 1616.89 | 81.70 | 4.77 | -1.373 | 0.267 |
| eb72h_0412563_8_0 | 1612.41 | 81.48 | 4.41 | -1.426 | 0.286 |
| eb72a_0412563_8_0 | 1608.24 | 81.27 | 3.67 | -1.601 | 0.139 |
| eb72b_0412563_8_0 | 1613.32 | 81.52 | 4.48 | -1.666 | 0.167 |
| eb72n_0412563_8_0 | 1611.80 | 81.45 | 4.97 | -1.750 | 0.124 |

On the selected layout and direct launches even the best version lost
1.373%, SE 0.267. No confirmed improvement. Test [the actual
worker](twobuffers.md) on the lower-clock NVL with the independent first
product outside the graph for the controls.
