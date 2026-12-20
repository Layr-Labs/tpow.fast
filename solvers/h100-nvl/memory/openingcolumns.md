# Per-column return on the opening pair

## Prediction before changes, 2026-12-19 UTC

The [projection comparison](columnslots.md) suggests a benefit of 0.35%
over the short control for returning sets of columns independently. The
[opening pair](shortworker.md) uses the same side group of 16 readers, but
also has a smaller set of four readers covering one row of every sixteen
in four visits. Try returning the location bits for rank 3 only, then for
both sets of readers. For the four-reader case count four returns per row,
after the last of the four visits, and use the same bit mask in the
sixteen-column pass after a miss. Test both 4-slot and 8-slot sets. An
improvement of 0.2 to 0.4% on the opening would be relevant, even assuming
half that in the full worker. A major risk is the instruction count in a
kernel that already includes two embedding pairs. Require isolated timing
against the exact earlier version and a demonstration that the new shared
word does not interfere with the embedding or bias buffers.

## Ownership

Keep the existing return array. Rank 3 only uses keys 4i + 3 and the
rotating readers use 16i + 14. These keys have no shared-row return. After
a successful acquire by the writer, keep the same publication counter as
the ordinary opening, with one location bit in the upper bytes per column
as in the final pair. Rank 3 can reuse tile 66 plus the producer index
modulo the capacity. The rotating set can reuse tile 321 plus the producer
visit divided by four, then reduced modulo the capacity. Keep the two sets
separate. The regular reader groups do not set any upper bits. Both
independent sets can replay with sixteen readers and use the exact same
addresses from the recorded bits.

```
g++ -std=c++17 -Wall -Wextra -O3 check103.cpp -o check103
./check103
```

The host model checked capacities 2, 3, 4, 5, 6 and 8 with 256 wide visits
and lead 2 or 64 rotating visits and lead 1. In the latter case the model
checks the remaining three reads before returning the row, including when
a single block misses. Each case tests the releases, credits, overwrite
condition and all seventeen possible publication counts from zero through
sixteen. All 45,936 cases passed for 9,907,488 rows, including 2,178,055
with mixed locations, 30,869,124 columns reused and 5,348,754 rows
replayed.

## Configurations

All based on sc94i. The table gives the capacity on each set, the probe
step and the step where all threads receive the result, followed by the
step that returns each credit. A zero capacity disables the change for
that group. Split means leave alternating columns at their permanent
location. Before and after place the readers entirely before or after
their producers with just one probe, for deterministic recovery checks. A
pair of numbers identifies the forced visit and block.

| oc103 | 16 | 4 | Probe | Distribute | Return | Diagnostic |
|---|---:|---:|---:|---:|---:|---|
| a | 4 | 0 | 10 | 14 | 15 | – |
| b | 3 | 0 | 10 | 14 | 15 | – |
| c | 5 | 0 | 10 | 14 | 15 | – |
| d | 6 | 0 | 10 | 14 | 15 | – |
| e | 8 | 0 | 10 | 14 | 15 | – |
| f | 4 | 0 | 4 | 14 | 15 | – |
| g | 4 | 0 | 8 | 12 | 15 | – |
| h | 4 | 0 | 10 | 14 | 14 | – |
| i | 4 | 4 | 10 | 14 | 15 | – |
| j | 4 | 2 | 10 | 14 | 15 | – |
| k | 4 | 3 | 10 | 14 | 15 | – |
| l | 8 | 4 | 10 | 14 | 15 | – |
| m | 8 | 8 | 10 | 14 | 15 | – |
| n | 0 | 4 | 10 | 14 | 15 | – |
| o | 4 | 4 | 10 | 14 | 14 | – |
| p | 8 | 0 | 10 | 14 | 14 | – |
| u | 4 | 4 | 10 | 14 | 15 | split – |
| v | 4 | 4 | 10 | 14 | 15 | split 136 / 13 |
| w | 4 | 4 | 10 | 14 | 15 | split 136 / 19 |
| x | 4 | 4 | 10 | 14 | 15 | before |
| y | 4 | 4 | 10 | 14 | 15 | after |
| z | 4 | 4 | 10 | 14 | 15 | 252 / all |

## Development builds

CUDA 12.8.93. All 22 builds passed with zero stack frames, register spills
or C751 warnings reported in the tested paths. co_pair used 162 or 164
registers, co_side used 165 or 166 and again16 used 164. The instruction
check did not flag any suspect polling conflict. The driver also reads the
masks and credits after every correctness test. Reject a reused column if
its previous row did not get every required credit. Reject a returned row
after a miss or a high bit from a disabled set.

```
for t in oc103{a..p} oc103{u..z}; do
    "$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$t.cu" -L "$root/lib" -o "$tmp/bin128/$t.so"
    "$tmp/cuda134/bin/cuobjdump" -sass "$tmp/bin128/$t.so" > "$tmp/bin128/$t.sass"
done
"$NVCC" -std=c++17 -arch=sm_90a -O3 -lineinfo -I "$src" -I "$worker" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr rd103.cu -L "$root/lib" --cudart shared -ldl -o "$tmp/bin128/rd103"
```

## Device checks

Stock NVIDIA H100 NVL at the default 310 W, driver 595.112.13, EPYC 9654
96-Core Emb Processor, 2026-12-19 UTC. Same session as the [release
checks](pairedrelease.md). The weight scan selected 0124563 ten times out
of ten with median 110.5 µs. The next layout 0451236 took 13.56% longer.
The 564 configurations compared 830,472,192 output bytes on two inputs.
All matched. On layout 4015263 in oc103p there was a natural retry of all
63 rotating rows. All other main grid checks needed no retry. The full
retry, forced late misses and mixed column versions also matched in all 26
configurations under Compute Sanitizer (two inputs and zero memory errors)
and with direct launches (five inputs).

```
/workspace/scope/weights8 10 6 1037537 1 48
args=(fepr0_0124563_8_0 eb72n_0124563_8_0 sc94i_0124563_8_0 sc94b_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for k in oc103a oc103b oc103c oc103d oc103e oc103f oc103g oc103h oc103i oc103j oc103k oc103l oc103m oc103n oc103o oc103p; do args+=("${k}_${o}_8_0"); done
done
VERIFY=1 RAND=1037392 timeout -k2 95 /workspace/scope/rd103 1 1 0 "${args[@]}"
VERIFY=1 RAND=1034407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd103 1 1 0 fepr0_0124563_8_0 eb72n_0124563_8_0 sc94i_0124563_8_0 sc94b_0124563_8_0 oc103a_0124563_8_0 oc103b_0124563_8_0 oc103c_0124563_8_0 oc103d_0124563_8_0 oc103e_0124563_8_0 oc103f_0124563_8_0 oc103g_0124563_8_0 oc103h_0124563_8_0 oc103i_0124563_8_0 oc103j_0124563_8_0 oc103k_0124563_8_0 oc103l_0124563_8_0 oc103m_0124563_8_0 oc103n_0124563_8_0 oc103o_0124563_8_0 oc103p_0124563_8_0 oc103u_0124563_8_0 oc103v_0124563_8_0 oc103w_0124563_8_0 oc103x_0124563_8_0 oc103y_0124563_8_0 oc103z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=1035045 timeout -k2 50 /workspace/scope/rd103 1 4 0 fepr0_0124563_8_0 eb72n_0124563_8_0 sc94i_0124563_8_0 sc94b_0124563_8_0 oc103a_0124563_8_0 oc103b_0124563_8_0 oc103c_0124563_8_0 oc103d_0124563_8_0 oc103e_0124563_8_0 oc103f_0124563_8_0 oc103g_0124563_8_0 oc103h_0124563_8_0 oc103i_0124563_8_0 oc103j_0124563_8_0 oc103k_0124563_8_0 oc103l_0124563_8_0 oc103m_0124563_8_0 oc103n_0124563_8_0 oc103o_0124563_8_0 oc103p_0124563_8_0 oc103u_0124563_8_0 oc103v_0124563_8_0 oc103w_0124563_8_0 oc103x_0124563_8_0 oc103y_0124563_8_0 oc103z_0124563_8_0
```

The retry lengths are maxima over the checked calls. Other numbers are
medians, for counts of columns reused, rows split between locations and
rows with all credits. Columns 16 and 4 identify the two groups of
readers.

### All layouts

| Kernel | N | Retry max 16 | Retry max 4 | Reuse 16 | Reuse 4 | Mixed 16 | Mixed 4 | Credits 16 | Credits 4 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| oc103a | 70 | 0 | 0 | 4000.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103b | 70 | 0 | 0 | 3192.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103c | 70 | 0 | 0 | 3984.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103d | 70 | 0 | 0 | 3968.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103e | 70 | 0 | 0 | 3936.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103f | 70 | 0 | 0 | 4000.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103g | 70 | 0 | 0 | 4000.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103h | 70 | 0 | 0 | 4000.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |
| oc103i | 70 | 0 | 0 | 4000.0 | 944.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103j | 70 | 0 | 0 | 4000.0 | 976.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103k | 70 | 0 | 0 | 4000.0 | 960.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103l | 70 | 0 | 0 | 3936.0 | 944.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103m | 70 | 0 | 0 | 3936.0 | 880.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103n | 70 | 0 | 0 | 0.0 | 944.0 | 0.0 | 0.0 | 0.0 | 63.0 |
| oc103o | 70 | 0 | 0 | 4000.0 | 944.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103p | 70 | 0 | 63 | 3936.0 | 0.0 | 0.0 | 0.0 | 254.0 | 0.0 |


### Memory check

| Kernel | N | Retry max 16 | Retry max 4 | Reuse 16 | Reuse 4 | Mixed 16 | Mixed 4 | Credits 16 | Credits 4 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| oc103a | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103b | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103c | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103d | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103e | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103f | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103g | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103h | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103i | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103j | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103k | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103l | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103m | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103n | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103o | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103p | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103u | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103v | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103w | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103x | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| oc103y | 2 | 0 | 0 | 0.0 | 0.0 | 0.0 | 0.0 | 254.0 | 63.0 |
| oc103z | 2 | 254 | 63 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |


### Direct launches

| Kernel | N | Retry max 16 | Retry max 4 | Reuse 16 | Reuse 4 | Mixed 16 | Mixed 4 | Credits 16 | Credits 4 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| oc103a | 5 | 0 | 0 | 4000 | 0 | 0 | 0 | 254 | 0 |
| oc103b | 5 | 0 | 0 | 2912 | 0 | 1 | 0 | 254 | 0 |
| oc103c | 5 | 0 | 0 | 3984 | 0 | 0 | 0 | 254 | 0 |
| oc103d | 5 | 0 | 0 | 3968 | 0 | 0 | 0 | 254 | 0 |
| oc103e | 5 | 0 | 0 | 3936 | 0 | 0 | 0 | 254 | 0 |
| oc103f | 5 | 0 | 0 | 4000 | 0 | 0 | 0 | 254 | 0 |
| oc103g | 5 | 0 | 0 | 4000 | 0 | 0 | 0 | 254 | 0 |
| oc103h | 5 | 0 | 0 | 4000 | 0 | 0 | 0 | 254 | 0 |
| oc103i | 5 | 0 | 0 | 4000 | 944 | 0 | 0 | 254 | 63 |
| oc103j | 5 | 0 | 0 | 4000 | 976 | 0 | 0 | 254 | 63 |
| oc103k | 5 | 0 | 0 | 4000 | 960 | 0 | 0 | 254 | 63 |
| oc103l | 5 | 0 | 0 | 3936 | 944 | 0 | 0 | 254 | 63 |
| oc103m | 5 | 0 | 0 | 3936 | 880 | 0 | 0 | 254 | 63 |
| oc103n | 5 | 0 | 0 | 0 | 944 | 0 | 0 | 0 | 63 |
| oc103o | 5 | 0 | 0 | 4000 | 944 | 0 | 0 | 254 | 63 |
| oc103p | 5 | 0 | 0 | 3936 | 0 | 0 | 0 | 254 | 0 |
| oc103u | 5 | 0 | 0 | 2000 | 472 | 250 | 59 | 254 | 63 |
| oc103v | 5 | 120 | 0 | 1064 | 472 | 133 | 59 | 133 | 63 |
| oc103w | 5 | 0 | 30 | 2000 | 256 | 250 | 32 | 254 | 32 |
| oc103x | 5 | 254 | 63 | 0 | 0 | 0 | 0 | 0 | 0 |
| oc103y | 5 | 0 | 0 | 0 | 0 | 0 | 0 | 254 | 63 |
| oc103z | 5 | 4 | 1 | 3984 | 944 | 0 | 0 | 249 | 61 |

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1670.5 TOPS.

`DIRECT=1 RAND=10321103 timeout -k3 149 /workspace/scope/rd55 18 16 0 sc94i_0124563_8_0 sc94b_0124563_8_0 fepr0_0124563_8_0 oc103a_0124563_8_0 oc103b_0124563_8_0 oc103c_0124563_8_0 oc103d_0124563_8_0 oc103e_0124563_8_0 oc103f_0124563_8_0 oc103g_0124563_8_0 oc103h_0124563_8_0 oc103i_0124563_8_0 oc103j_0124563_8_0 oc103k_0124563_8_0 oc103l_0124563_8_0 oc103m_0124563_8_0 oc103n_0124563_8_0 oc103o_0124563_8_0 oc103p_0124563_8_0`

428 samples, 1005.0 MHz, 309.27 W, 57 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc94i_0124563_8_0 | 1000.65 | 59.90 | 1.14 | +0.000 | 0.000 |
| oc103a_0124563_8_0 | 1000.70 | 59.90 | 0.59 | -0.003 | 0.053 |
| oc103g_0124563_8_0 | 1000.71 | 59.90 | 1.29 | -0.058 | 0.101 |
| oc103l_0124563_8_0 | 999.98 | 59.86 | 0.48 | -0.098 | 0.034 |
| oc103h_0124563_8_0 | 999.47 | 59.83 | 0.56 | -0.112 | 0.077 |
| oc103i_0124563_8_0 | 1000.28 | 59.88 | 1.28 | -0.130 | 0.123 |
| oc103p_0124563_8_0 | 999.41 | 59.83 | 0.84 | -0.151 | 0.048 |
| oc103m_0124563_8_0 | 1000.06 | 59.87 | 0.77 | -0.153 | 0.088 |
| sc94b_0124563_8_0 | 997.31 | 59.70 | 1.11 | -0.158 | 0.106 |
| oc103f_0124563_8_0 | 1000.62 | 59.90 | 1.31 | -0.158 | 0.114 |
| oc103j_0124563_8_0 | 999.78 | 59.85 | 1.52 | -0.198 | 0.086 |
| oc103n_0124563_8_0 | 998.38 | 59.77 | 0.72 | -0.222 | 0.071 |
| oc103e_0124563_8_0 | 1000.45 | 59.89 | 2.17 | -0.302 | 0.240 |
| oc103b_0124563_8_0 | 996.81 | 59.67 | 1.25 | -0.486 | 0.108 |
| oc103k_0124563_8_0 | 998.37 | 59.76 | 1.74 | -0.535 | 0.145 |
| oc103o_0124563_8_0 | 994.39 | 59.53 | 0.59 | -0.596 | 0.066 |
| oc103d_0124563_8_0 | 988.30 | 59.16 | 0.82 | -1.114 | 0.073 |
| oc103c_0124563_8_0 | 990.03 | 59.27 | 1.76 | -1.229 | 0.143 |
| fepr0_0124563_8_0 | 977.49 | 58.51 | 2.19 | -2.379 | 0.209 |

## Decision

No candidate beat the sc94i control on average. The closest was oc103a at
−0.003% with SE 0.053 despite reusing almost all eligible columns.
Updating both sets of readers in oc103i cost 0.130% with SE 0.123.
Distances of five and six with the wide group cost more than 1%. The extra
bookkeeping gives no measured gain in this pair. Keep the existing opening
and stop the [proposed integration](openingreturn.md) before further GPU
work.
