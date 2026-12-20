# Grouping eight projection readers

## Before changes, 2026-12-19 UTC

Try the same larger cluster as in [the opening](independentcluster.md) on
the last pair. With 231 visits the ordinary two-row cycle would leave an
extra visit at the end. Use that visit at the beginning instead, when all
required inputs are available. Let rank zero begin on row 58 in the
16-block group and the other rank begin on row zero of the 4-block group,
both for output columns zero through three. Let the four-block group begin
on row 58 at columns four through seven instead of row zero in columns
zero through three. Now each of the 230 later visits can read a pair of
rows, rotating between both column groups. The other eight columns are
unchanged. Keep every output contribution, including the first 32-channel
reductions, present exactly once. Use the same longest-suffix repair as
before with a count based on the missed row index, independent of the
order of its visits. Compare against both a 1 by 8 variant and the earlier
layout. Target 0.3 to 0.7% on the final pair, with the largest expected
reduction in activation and weight requests on the two-row version.

## Host checks

Use all 14 uninstrumented schedules. Check exact equality of the set of
input and output tiles against the handoff with only pairs. For each of
the 16 stages check that the cached activation and weight match the panel
expected at that stage after any reuse. Check the bias bank, the trigger
index for each handoff and every peer's column or row, reuse flag and
phase in each multicast. The first two visits of the four-block group
select different sets of columns. Require another weight and bias load on
its second visit. Also check that each missed row corresponds to the first
partial sum in the cleared range.

```
g++ -std=c++17 -Wall -Wextra -Wno-unused-parameter -O2 -I "$src" check90.cpp -o check90 && ./check90
cases 14 visits 64736 stages 1035776 handoffs 50752 peers 284704 OK
```

Use wc90a through d with 2, 4, 8 and 16 visits to prepared rows. For e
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
twelve-block and retry kernels were 158 to 160, 156 to 157, 159 and 154.

```
for t in wc90{a..n} wc90{u..z}; do
    "$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$t.cu" -L "$root/lib" -o "$tmp/bin128/$t.so"
    "$tmp/cuda134/bin/cuobjdump" -sass "$tmp/bin128/$t.so" > "$tmp/bin128/$t.sass"
done
```

## Device checks

NVIDIA H100 NVL, default 310 W, driver 595.112.13, AMD EPYC 9654,
2026-12-19 UTC. Same unchanged control as [the combined
test](tworeleases.md), and the same weight test as the [opening
pair](independentcluster.md). Use placement 0412356 for the timing and
separate checks.

```
args=(prhead0_0124563_8_0 pj71h_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0)
for order in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for name in wc90a wc90b wc90c wc90d wc90e wc90f wc90g wc90h wc90i wc90j wc90k wc90l wc90m wc90n; do
        args+=("${name}_${order}_8_0")
    done
done
VERIFY=1 RAND=907392 timeout -k2 95 /workspace/scope/rd90 1 1 1 "${args[@]}"
VERIFY=1 RAND=904407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd90 1 1 1 prhead0_0412356_8_0 pj71h_0412356_8_0 rf85a_0412356_8_0 rf85h_0412356_8_0 wc90a_0412356_8_0 wc90b_0412356_8_0 wc90c_0412356_8_0 wc90d_0412356_8_0 wc90e_0412356_8_0 wc90f_0412356_8_0 wc90g_0412356_8_0 wc90h_0412356_8_0 wc90i_0412356_8_0 wc90j_0412356_8_0 wc90k_0412356_8_0 wc90l_0412356_8_0 wc90m_0412356_8_0 wc90n_0412356_8_0 wc90u_0412356_8_0 wc90v_0412356_8_0 wc90w_0412356_8_0 wc90x_0412356_8_0 wc90y_0412356_8_0 wc90z_0412356_8_0
VERIFY=1 DIRECT=1 RAND=905045 timeout -k2 50 /workspace/scope/rd90 1 4 1 prhead0_0412356_8_0 pj71h_0412356_8_0 rf85a_0412356_8_0 rf85h_0412356_8_0 wc90a_0412356_8_0 wc90b_0412356_8_0 wc90c_0412356_8_0 wc90d_0412356_8_0 wc90e_0412356_8_0 wc90f_0412356_8_0 wc90g_0412356_8_0 wc90h_0412356_8_0 wc90i_0412356_8_0 wc90j_0412356_8_0 wc90k_0412356_8_0 wc90l_0412356_8_0 wc90m_0412356_8_0 wc90n_0412356_8_0 wc90u_0412356_8_0 wc90v_0412356_8_0 wc90w_0412356_8_0 wc90x_0412356_8_0 wc90y_0412356_8_0 wc90z_0412356_8_0
```

All 494 entries returned the same 25952256 bytes. No retries among the 980
observations of the ordinary variants. All 24 passed once under memcheck
with no errors and another four times with direct launches. In both tests
all unforced variants reported zero retries. The forced kernels u to z
reported exactly 93, 93, 1, 227, 0 and 94 on all five direct and two
memcheck observations.

## Last pair comparison

Use CUDA events on graphs. Shuffle the workers and reverse the order for
the next measurement. Values exclude input preparation, earlier layers and
digest, with no CPU samples. Peak is the nominal 1670.5 TOPS. Change is
the average gain against rf85a in the paired trials, SE in percentage
points.

`RAND=906430 timeout -k3 135 /workspace/scope/rd54 18 16 1 rf85a_0412356_8_0 rf85h_0412356_8_0 prhead0_0412356_8_0 wc90a_0412356_8_0 wc90b_0412356_8_0 wc90c_0412356_8_0 wc90d_0412356_8_0 wc90e_0412356_8_0 wc90f_0412356_8_0 wc90g_0412356_8_0 wc90h_0412356_8_0 wc90i_0412356_8_0 wc90j_0412356_8_0 wc90k_0412356_8_0 wc90l_0412356_8_0 wc90m_0412356_8_0 wc90n_0412356_8_0`

355 samples, 1125.0 MHz, 306.58 W, 60 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0412356_8_0 | 1079.50 | 64.62 | 0.62 | +0.501 | 0.056 |
| rf85h_0412356_8_0 | 1074.72 | 64.34 | 1.90 | +0.275 | 0.166 |
| wc90h_0412356_8_0 | 1073.35 | 64.25 | 1.53 | +0.180 | 0.153 |
| wc90n_0412356_8_0 | 1073.29 | 64.25 | 1.82 | +0.142 | 0.149 |
| wc90j_0412356_8_0 | 1074.14 | 64.30 | 0.79 | +0.058 | 0.061 |
| wc90k_0412356_8_0 | 1072.58 | 64.21 | 0.73 | +0.051 | 0.123 |
| wc90i_0412356_8_0 | 1074.26 | 64.31 | 2.07 | +0.043 | 0.113 |
| wc90f_0412356_8_0 | 1073.57 | 64.27 | 2.04 | +0.036 | 0.136 |
| wc90b_0412356_8_0 | 1074.25 | 64.31 | 1.73 | +0.021 | 0.121 |
| wc90e_0412356_8_0 | 1072.51 | 64.20 | 1.91 | +0.016 | 0.092 |
| wc90d_0412356_8_0 | 1073.95 | 64.29 | 1.01 | +0.009 | 0.102 |
| rf85a_0412356_8_0 | 1074.53 | 64.32 | 0.95 | +0.000 | 0.000 |
| wc90c_0412356_8_0 | 1074.08 | 64.30 | 1.07 | -0.077 | 0.085 |
| wc90m_0412356_8_0 | 1072.49 | 64.20 | 1.95 | -0.083 | 0.153 |
| wc90g_0412356_8_0 | 1074.13 | 64.30 | 1.06 | -0.089 | 0.095 |
| wc90a_0412356_8_0 | 1073.13 | 64.24 | 1.88 | -0.102 | 0.142 |
| wc90l_0412356_8_0 | 1073.23 | 64.25 | 0.60 | -0.140 | 0.075 |

Reverted. The largest apparent gain over rf85a among the new variants was
0.180%, SE 0.153, and none improved on the mean gain of rf85h. The
independent prhead0 led rf85a by 0.501%, SE 0.056, on this allocation. The
whole worker on the previous allocation gained instead. Check [the
placement](sideplacement.md), [the timeline](combinedtrace.md) and full
worker comparison separately.
