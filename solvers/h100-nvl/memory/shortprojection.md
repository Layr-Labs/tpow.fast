# A short prefix for the last two products

## Hypothesis before editing, 2026-12-19 UTC

Try reducing both ends of [the last pair](sideprojection.md) to four
visits. In between, 64 blocks produce four tile rows per step for 248
steps. Three roles of 16 cooperative readers use sliding buffers and a
fourth role of sixteen separate blocks still has a bounded wait and a
replay. The remaining four blocks work on both layers, completing 31 extra
rows of the earlier layer and then 31 of the later layer in two launches
on the same stream. The ordinary prefix and suffix each cover 33 rows,
giving 33 + 992 + 31 = 1056 rows per layer. The main sequence still has
256 visits. The 3 by 246 rolling rows and the extra 17 one-way handoffs
could save 0.3 to 0.6% over the older projection on a 310 W NVL. An extra
stream, loss of cache locality or an unbalanced four-block launch could
cost more.

Keep all four extra blocks independent of the cooperative grid. They can
transfer their own 31 finished rows or use ordinary rows from the prefill
if the displaced rows are restored to the closing pass. First test the
direct version using their own inputs, a serpentine walk over all 31 rows,
and a 1 by 2 cluster. Compare complete projection buffers, including
partial timeout and the case where all non-prefilled requests time out.
Publication and returns still use separate credit sets. The launch of each
kernel on a different stream must have no read dependency without a
recorded event or the optional handoff protocol.

## Arrangement and variants

Put the first three cooperative prefills of two rows after the initial E
independent visits. Use physical rows 33 to 38 for the other end of the
rolling path and 39 to 38+E for the late fourth producer. Read all
remaining precomputed and late rows in a single pass starting at 6+E. The
fourth rank serves the remaining 248-E visits through row 286. The four
separate blocks work on rows 287 to 317 inclusive. For the rolling buffers
use the same physical layout as the earlier projection, moved to 318 for a
total of 738 tile rows taken in sequence. The independent reductions and
any replay are confined to rows below 287. Test whether reading fewer rows
in sequence per step of the four blocks improves their cache use.

The first schedule passed all 35 layouts on the host. The builds of a, h,
p and x compiled with 158 to 160 main registers and no spills. Use a
through d with E=2, 4, 8 and 16. For e and f start the independent set at
phase 0 and 16 instead of 24. For g start the four blocks at phase 16
instead of zero. For h, i and j aggregate the three warp group releases
into one for E=2, 4 and 8. In k submit the four blocks before the sixteen
in host order. In l use straight row order at a column change, in m
reverse the order of the four sets of columns for the second product. Use
16, 8 and 4 rows per group for n, o and p, with the final group shortened
as needed. Unless noted use E=2, phase 24, 31 rows and a serpentine walk.
The four diagnostic variants w, x, y and z miss on the last visit, run
before or after the cooperative kernel and miss on visit 137,
respectively.

## Host verification

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos95.cpp -o pos95 && ./pos95
cases 560 tiles 18923520 stages 302776320 peers 248872960 failures 961600 replay checks 122582784 OK
```

All 16 ordinary variants passed the checks across 35 schedules. This
includes the addresses and masks of each activation, reuse of loaded
weights and biases, coverage of the independent four blocks in both of
their products, last-row and recovery addresses and the remaining barrier
credits. The suffix replay model enumerated pairs of first missed indices
up to and including the case with no miss and reassembled all
contributions on each cleared row.

## Build check

All 20 candidates compiled at CUDA 12.8.93. There were no C751 messages,
stack frames, register spills or candidates for an ambiguous barrier poll
in the checked kernels. Register counts for the main, independent sixteen,
auxiliary first and second product and replay kernels were 158 to 160, 155
to 156, 156 to 157, 154 and 154.

```
for t in sc95{a..p} sc95{w..z}; do
    "$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$t.cu" -L "$root/lib" -o "$tmp/bin128/$t.so"
    "$tmp/cuda134/bin/cuobjdump" -sass "$tmp/bin128/$t.so" > "$tmp/bin128/$t.sass"
done
```

## Device checks

NVIDIA H100 NVL at the default 310 W, driver 595.112.13, AMD EPYC 9454,
2026-12-19 UTC. On the same allocation as the [opening
pair](shortopening.md), with the same unchanged reference worker and
selection of 0124563 by the layout proxy. Use graph launches on the last
pair except for the explicit direct comparison.

```
args=(prhead0_0124563_8_0 pj71h_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0)
for order in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for name in sc95a sc95b sc95c sc95d sc95e sc95f sc95g sc95h sc95i sc95j sc95k sc95l sc95m sc95n sc95o sc95p; do
        args+=("${name}_${order}_8_0")
    done
done
VERIFY=1 RAND=957392 timeout -k2 95 /workspace/scope/rd95 1 1 1 "${args[@]}"
VERIFY=1 RAND=954407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd95 1 1 1 prhead0_0124563_8_0 pj71h_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95b_0124563_8_0 sc95c_0124563_8_0 sc95d_0124563_8_0 sc95e_0124563_8_0 sc95f_0124563_8_0 sc95g_0124563_8_0 sc95h_0124563_8_0 sc95i_0124563_8_0 sc95j_0124563_8_0 sc95k_0124563_8_0 sc95l_0124563_8_0 sc95m_0124563_8_0 sc95n_0124563_8_0 sc95o_0124563_8_0 sc95p_0124563_8_0 sc95w_0124563_8_0 sc95x_0124563_8_0 sc95y_0124563_8_0 sc95z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=955045 timeout -k2 50 /workspace/scope/rd95 1 4 1 prhead0_0124563_8_0 pj71h_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95b_0124563_8_0 sc95c_0124563_8_0 sc95d_0124563_8_0 sc95e_0124563_8_0 sc95f_0124563_8_0 sc95g_0124563_8_0 sc95h_0124563_8_0 sc95i_0124563_8_0 sc95j_0124563_8_0 sc95k_0124563_8_0 sc95l_0124563_8_0 sc95m_0124563_8_0 sc95n_0124563_8_0 sc95o_0124563_8_0 sc95p_0124563_8_0 sc95w_0124563_8_0 sc95x_0124563_8_0 sc95y_0124563_8_0 sc95z_0124563_8_0
```

All 564 cases agreed across all 25952256 bytes. None of the 1120
observations of the new schedules required recovery.

All 24 passed once under memcheck with no errors and four times with
direct launches. On all five direct and two memcheck observations the only
retries were on the diagnostic kernels. The counts for w through z were
exactly 1, 244, 0 and 111.

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1670.5 TOPS. No CPU samples.

`RAND=956430 timeout -k3 149 /workspace/scope/rd54 18 16 1 rf85a_0124563_8_0 rf85h_0124563_8_0 prhead0_0124563_8_0 sc95a_0124563_8_0 sc95b_0124563_8_0 sc95c_0124563_8_0 sc95d_0124563_8_0 sc95e_0124563_8_0 sc95f_0124563_8_0 sc95g_0124563_8_0 sc95h_0124563_8_0 sc95i_0124563_8_0 sc95j_0124563_8_0 sc95k_0124563_8_0 sc95l_0124563_8_0 sc95m_0124563_8_0 sc95n_0124563_8_0 sc95o_0124563_8_0 sc95p_0124563_8_0`

406 samples, 1065.0 MHz, 308.70 W, 66 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc95h_0124563_8_0 | 1045.80 | 62.60 | 3.12 | +0.432 | 0.210 |
| sc95f_0124563_8_0 | 1045.33 | 62.58 | 2.07 | +0.424 | 0.159 |
| sc95k_0124563_8_0 | 1049.15 | 62.80 | 2.76 | +0.415 | 0.165 |
| sc95a_0124563_8_0 | 1046.52 | 62.65 | 2.34 | +0.397 | 0.186 |
| sc95o_0124563_8_0 | 1048.29 | 62.75 | 2.92 | +0.379 | 0.215 |
| sc95e_0124563_8_0 | 1048.21 | 62.75 | 2.57 | +0.365 | 0.160 |
| sc95l_0124563_8_0 | 1045.96 | 62.61 | 2.75 | +0.314 | 0.124 |
| sc95n_0124563_8_0 | 1044.56 | 62.53 | 2.95 | +0.310 | 0.128 |
| sc95p_0124563_8_0 | 1044.77 | 62.54 | 2.83 | +0.242 | 0.206 |
| sc95b_0124563_8_0 | 1042.10 | 62.38 | 2.95 | +0.239 | 0.202 |
| sc95m_0124563_8_0 | 1045.81 | 62.60 | 3.57 | +0.188 | 0.230 |
| rf85h_0124563_8_0 | 1044.15 | 62.51 | 3.11 | +0.123 | 0.182 |
| sc95g_0124563_8_0 | 1043.60 | 62.47 | 2.59 | +0.110 | 0.150 |
| sc95i_0124563_8_0 | 1041.83 | 62.37 | 2.68 | +0.103 | 0.219 |
| sc95j_0124563_8_0 | 1039.04 | 62.20 | 2.86 | +0.028 | 0.186 |
| rf85a_0124563_8_0 | 1042.08 | 62.38 | 2.87 | +0.000 | 0.000 |
| sc95c_0124563_8_0 | 1038.04 | 62.14 | 3.81 | -0.358 | 0.202 |
| sc95d_0124563_8_0 | 1036.85 | 62.07 | 2.88 | -0.436 | 0.132 |
| prhead0_0124563_8_0 | 1029.91 | 61.65 | 2.15 | -1.120 | 0.147 |

The first four point estimates (h, f, k, a) all use two rows of lead, with
gains of 0.40 to 0.43 percent against rf85a. A lead of eight or sixteen on
the default placement lost ground. Repeat the four on a second input
against both R85 builds and the independent products.

## Repeat against the independent products

`RAND=952692 timeout -k3 118 /workspace/scope/rd54 26 24 1 prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 sc95k_0124563_8_0 sc95f_0124563_8_0`

313 samples, 1065.0 MHz, 308.82 W, 67 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc95k_0124563_8_0 | 1041.82 | 62.37 | 3.21 | +1.833 | 0.206 |
| sc95h_0124563_8_0 | 1039.63 | 62.23 | 3.42 | +1.771 | 0.198 |
| sc95f_0124563_8_0 | 1039.86 | 62.25 | 2.59 | +1.711 | 0.181 |
| sc95a_0124563_8_0 | 1039.54 | 62.23 | 2.27 | +1.705 | 0.212 |
| rf85a_0124563_8_0 | 1040.16 | 62.27 | 2.97 | +1.692 | 0.124 |
| rf85h_0124563_8_0 | 1037.52 | 62.11 | 3.07 | +1.537 | 0.182 |
| prhead0_0124563_8_0 | 1020.55 | 61.09 | 2.94 | +0.000 | 0.000 |

On the second input gains against independent products reached 1.833
percent for k and 1.771 percent for h versus 1.692 percent for rf85a. The
advantage against the previous pair looks much smaller than the original
screen. Use rf85a as the direct reference for one last comparison, keeping
k, f, h and the alternative rf85h.

## Direct repeat against rf85a

`RAND=953019 timeout -k3 55 /workspace/scope/rd54 19 18 1 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95k_0124563_8_0 sc95f_0124563_8_0 sc95h_0124563_8_0`

127 samples, 1065.0 MHz, 308.74 W, 67 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc95h_0124563_8_0 | 1039.51 | 62.23 | 6.15 | +0.097 | 0.150 |
| rf85a_0124563_8_0 | 1041.55 | 62.35 | 5.27 | +0.000 | 0.000 |
| sc95f_0124563_8_0 | 1038.67 | 62.18 | 5.53 | -0.078 | 0.196 |
| sc95k_0124563_8_0 | 1038.53 | 62.17 | 5.30 | -0.119 | 0.308 |
| rf85h_0124563_8_0 | 1039.89 | 62.25 | 5.18 | -0.188 | 0.302 |

## Paired checks on the finalists

Use the same observed pairs, changing only the denominator. The median of
the paired differences and the number of positive pairs show the effect of
unusually slow trials.

| Candidate | Reference | Experiment | Pairs | Mean % | SE | Median % | Wins |
|---|---|---|---:|---:|---:|---:|---:|
| sc95k | rf85a | screen | 8 | +0.415 | 0.165 | +0.290 | 7 |
| sc95k | rf85a | repeat | 12 | +0.139 | 0.181 | +0.352 | 8 |
| sc95k | rf85a | final | 9 | -0.119 | 0.308 | +0.123 | 5 |
| sc95k | rf85h | screen | 8 | +0.294 | 0.274 | +0.171 | 5 |
| sc95k | rf85h | repeat | 12 | +0.292 | 0.149 | +0.298 | 10 |
| sc95k | rf85h | final | 9 | +0.070 | 0.137 | -0.032 | 4 |
| sc95f | rf85a | screen | 8 | +0.424 | 0.159 | +0.330 | 6 |
| sc95f | rf85a | repeat | 12 | +0.020 | 0.197 | +0.259 | 8 |
| sc95f | rf85a | final | 9 | -0.078 | 0.196 | +0.108 | 5 |
| sc95f | rf85h | screen | 8 | +0.303 | 0.241 | +0.148 | 7 |
| sc95f | rf85h | repeat | 12 | +0.173 | 0.149 | +0.185 | 9 |
| sc95f | rf85h | final | 9 | +0.119 | 0.389 | -0.101 | 2 |
| sc95h | rf85a | screen | 8 | +0.432 | 0.210 | +0.206 | 7 |
| sc95h | rf85a | repeat | 12 | +0.077 | 0.135 | +0.174 | 10 |
| sc95h | rf85a | final | 9 | +0.097 | 0.150 | -0.015 | 4 |
| sc95h | rf85h | screen | 8 | +0.311 | 0.254 | +0.281 | 6 |
| sc95h | rf85h | repeat | 12 | +0.231 | 0.121 | +0.111 | 8 |
| sc95h | rf85h | final | 9 | +0.295 | 0.419 | -0.064 | 4 |

## Decision

There was no clear gain on the final comparison versus rf85a. Against that
baseline h had a gain of 0.077 percent in the second series and 0.097
percent in the third, with standard errors of 0.135 and 0.150. The other
finalists had lower means in the third series. Keep rf85a as the control
for full workers using the [new opening](shortopening.md). The [block
times](shortcycles.md) explain why balancing the group of four deserves
more attention. Consider revisiting this schedule if their work can be
reduced without slowing the producers.
