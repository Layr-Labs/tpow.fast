# A larger cluster on the one-way side handoff

## Hypothesis before editing, 2026-12-19 UTC

The [opening readers](sideopening.md) and [projection
readers](sideprojection.md) now consume additional producer rows as they
are written. Eight of these blocks could cooperate more closely. The
[resident cluster check](residency.md) found that seven 16-block clusters,
one eight-block cluster and six pairs can overlap on H100 NVL. Leave the
cooperative 112 unchanged. Launch one eight-block group on the middle
stream, then 12 instead of 20 blocks on the other stream. The side handoff
remains one-way, bounded and recoverable independently on both streams.
The order and timing of execution are not correctness assumptions.

With all operand panels new, eight blocks in four pairs collectively
request four 48 KiB activation panels and eight 64 KiB weight panels. A
single 1 by 8 group saves three of the activation panels. A 2 by 4 group
saves two activation panels and four weight panels. In the latter, let two
ranks read adjacent rows and alternate between two sets of four output
columns on both. Retain the same set of weights from the second visit of
one two-row group to the first visit of the next. Test a straight rotation
as a control. The hope is a further 0.3 to 0.7% gain on each pair at 310
W, assuming enough prefills to tolerate the difference in arrival times.
Recheck the retry coverage against the different row indices and compare
without instrumentation before extending to a full worker.

## Host checks

Use all 14 uninstrumented schedules. Check exact equality of the set of
input and output tiles against the handoff with only pairs. For each of
the 16 stages check that the cached activation and weight match the panel
expected at that stage after any reuse. Check the bias bank, the trigger
index for each handoff and every peer's column or row, reuse flag and
phase in each multicast. The two rows of the eight-block group on visit i
are the even predecessor of i, including i when even, and its successor.
At the second visit to those rows the weights change but the activation
can be reused. For the default serpentine order, keep the same set of
weights from each such second visit to the next pair of rows.

```
g++ -std=c++17 -Wall -Wextra -Wno-unused-parameter -O2 -I "$src" check89.cpp -o check89 && ./check89
cases 14 visits 64960 stages 1039360 handoffs 50976 peers 285824 OK
```

Use wc89a through d with 2, 4, 8 and 16 visits to prepared rows. For e
start at phase zero, f and g use straight column order with 2 or 4
prepared rows. For h through j, publish once per producer block with 2, 4
and 8 prepared rows. For k and l use one row and eight columns, 2 or 4
prepared rows, and m like k with one publication per block. For n start at
phase 16. Unless noted use 2 by 4, phase 24, three publications per
producer block and two prepared rows. In the 1 by 8 case weights can
remain stationary.

Add six verification variants. Force a miss on the last row for w, put the
independent launches first or last at a lead of four for x or y, miss
input 137 for z, then miss input 138 in the twelve-block launch for v and
in a 1 by 8 group for u. In all cases a first missed row starts a sticky
failure, and the maximum remaining count determines the range of replay
over all 16 output columns. The eight-block group uses the new design for
the initial product only. The replay still uses eight pairs.

## Build check

All 20 candidates compiled at CUDA 12.8.93. There were no C751 messages,
stack frames, register spills or candidates for an ambiguous barrier poll
in the four checked kernels. Register counts for the main, eight-block,
twelve-block and retry kernels were 162, 161 to 164, 165 and 156 to 157.

```
for t in wc89{a..n} wc89{u..z}; do
    "$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$t.cu" -L "$root/lib" -o "$tmp/bin128/$t.so"
    "$tmp/cuda134/bin/cuobjdump" -sass "$tmp/bin128/$t.so" > "$tmp/bin128/$t.sass"
done
```

## Device checks

NVIDIA H100 NVL, default 310 W, driver 595.112.13, AMD EPYC 9654,
2026-12-19 UTC. Same unchanged control as [the combined
test](tworeleases.md). The weight-only test selected 0412356 on all ten
rounds, a 14.38% time gap to second place. Use it for the direct checks
and timing.

```
timeout -k3 62 /workspace/scope/weights8 10 6 897537 1 48 > data
args=(fepr0_0124563_8_0 eb72n_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0)
for order in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for name in wc89a wc89b wc89c wc89d wc89e wc89f wc89g wc89h wc89i wc89j wc89k wc89l wc89m wc89n; do
        args+=("${name}_${order}_8_0")
    done
done
VERIFY=1 RAND=897392 timeout -k2 95 /workspace/scope/rd89 1 1 0 "${args[@]}"
VERIFY=1 RAND=894407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd89 1 1 0 fepr0_0412356_8_0 eb72n_0412356_8_0 sf87a_0412356_8_0 sf87h_0412356_8_0 wc89a_0412356_8_0 wc89b_0412356_8_0 wc89c_0412356_8_0 wc89d_0412356_8_0 wc89e_0412356_8_0 wc89f_0412356_8_0 wc89g_0412356_8_0 wc89h_0412356_8_0 wc89i_0412356_8_0 wc89j_0412356_8_0 wc89k_0412356_8_0 wc89l_0412356_8_0 wc89m_0412356_8_0 wc89n_0412356_8_0 wc89u_0412356_8_0 wc89v_0412356_8_0 wc89w_0412356_8_0 wc89x_0412356_8_0 wc89y_0412356_8_0 wc89z_0412356_8_0
VERIFY=1 DIRECT=1 RAND=895045 timeout -k2 50 /workspace/scope/rd89 1 4 0 fepr0_0412356_8_0 eb72n_0412356_8_0 sf87a_0412356_8_0 sf87h_0412356_8_0 wc89a_0412356_8_0 wc89b_0412356_8_0 wc89c_0412356_8_0 wc89d_0412356_8_0 wc89e_0412356_8_0 wc89f_0412356_8_0 wc89g_0412356_8_0 wc89h_0412356_8_0 wc89i_0412356_8_0 wc89j_0412356_8_0 wc89k_0412356_8_0 wc89l_0412356_8_0 wc89m_0412356_8_0 wc89n_0412356_8_0 wc89u_0412356_8_0 wc89v_0412356_8_0 wc89w_0412356_8_0 wc89x_0412356_8_0 wc89y_0412356_8_0 wc89z_0412356_8_0
```

All 494 entries returned the same 830472192 bytes. Zero retries across 980
observations across the layout test. Then all 24 passed once under
memcheck with zero errors and another four times with direct launches.
Memcheck induced 207 to 230 replays on the normal kernels, while none
needed a replay in the direct tests. On five direct observations per
verification case the replay counts for u through z were exactly 94, 94,
1, 228, 0 and 95, respectively.

## Opening comparison

Use CUDA events across a direct pair. Shuffle forward and reverse the
sequence on its second pass. The table reports medians and the average
paired change in TOPS versus sf87a, with standard error in percentage
points. Values exclude input preparation, later layers and digest, with no
CPU samples. Peak is the nominal 1670.5 TOPS.

`DIRECT=1 RAND=892194 timeout -k3 135 /workspace/scope/rd55 18 16 0 sf87a_0412356_8_0 sf87h_0412356_8_0 fepr0_0412356_8_0 wc89a_0412356_8_0 wc89b_0412356_8_0 wc89c_0412356_8_0 wc89d_0412356_8_0 wc89e_0412356_8_0 wc89f_0412356_8_0 wc89g_0412356_8_0 wc89h_0412356_8_0 wc89i_0412356_8_0 wc89j_0412356_8_0 wc89k_0412356_8_0 wc89l_0412356_8_0 wc89m_0412356_8_0 wc89n_0412356_8_0`

367 samples, 1110.0 MHz, 307.11 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| wc89m_0412356_8_0 | 1047.95 | 62.73 | 1.41 | +0.183 | 0.232 |
| wc89b_0412356_8_0 | 1048.36 | 62.76 | 3.11 | +0.110 | 0.335 |
| wc89a_0412356_8_0 | 1047.92 | 62.73 | 2.19 | +0.109 | 0.243 |
| sf87a_0412356_8_0 | 1047.25 | 62.69 | 1.94 | +0.000 | 0.000 |
| sf87h_0412356_8_0 | 1048.88 | 62.79 | 2.59 | -0.022 | 0.261 |
| fepr0_0412356_8_0 | 1046.27 | 62.63 | 1.35 | -0.072 | 0.222 |
| wc89f_0412356_8_0 | 1045.59 | 62.59 | 1.97 | -0.083 | 0.142 |
| wc89n_0412356_8_0 | 1044.85 | 62.55 | 1.83 | -0.139 | 0.259 |
| wc89h_0412356_8_0 | 1046.43 | 62.64 | 2.13 | -0.183 | 0.186 |
| wc89e_0412356_8_0 | 1044.01 | 62.50 | 2.22 | -0.192 | 0.239 |
| wc89i_0412356_8_0 | 1046.70 | 62.66 | 2.28 | -0.231 | 0.239 |
| wc89k_0412356_8_0 | 1045.14 | 62.56 | 2.24 | -0.286 | 0.196 |
| wc89l_0412356_8_0 | 1042.51 | 62.41 | 2.71 | -0.327 | 0.223 |
| wc89g_0412356_8_0 | 1041.41 | 62.34 | 1.69 | -0.641 | 0.135 |
| wc89d_0412356_8_0 | 1039.73 | 62.24 | 2.06 | -0.723 | 0.165 |
| wc89c_0412356_8_0 | 1039.48 | 62.23 | 1.67 | -0.831 | 0.240 |
| wc89j_0412356_8_0 | 1035.73 | 62.00 | 2.04 | -0.940 | 0.202 |

Inconclusive for the 1 by 8 layout. wc89m gained 0.183% with SE 0.232. At
2 by 4, a and b did not establish a gain either. The longer leads c, d and
j all lost at least 0.72%. The difference between the existing opening
sf87a and independent fepr0 was small on this allocation. This did not
reproduce the gain on the previous card. Retain the existing layout for
now. Check [the placement](sideplacement.md) and [the
timeline](combinedtrace.md).
