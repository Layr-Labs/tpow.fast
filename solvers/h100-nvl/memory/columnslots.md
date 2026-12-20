# Returning locations by column in the projection

## Hypothesis before editing, 2026-12-19 UTC

In the [previous attempt at reuse](rowoverflow.md), all sixteen producers
agreed on one destination for a whole row. A compare-and-swap on each
block and an extra load on each independent reader erased the initial
advantage in the middle layers. Here the last layer has sixteen already
synchronized publications, one per output column. Each reader needs
consecutive 256-byte K chunks. Encode the destination of each chunk
independently with an additional bit in that column's ordinary release.
This removes the row-wide compare-and-swap and the additional address
table. The decision itself still needs an acquire load of the preceding
return counter by each block. Anticipate a 0.1 to 0.4% gain on the
projected pair if it can avoid even half the permanent 192 by 4096 stores
going out to device memory. Compare on the final pair where the input and
output allocations are separate and where one set of four blocks can run
at a different speed. Do not retain it without a repeat.

Keep the bounded one-way publication and the post-join replay. Require
sixteen complete reads of the row preceding this one by the capacity
before any of its columns can be reused. Otherwise use this column's
permanent slot. Individual blocks can make different decisions on the same
row. The count takes the low eight bits of a 32-bit publication. Only the
producer for column c can add bit 8+c. Readers acquire all bits and choose
the address according to the actual logical K panel pair for each
transfer. Replay uses exactly the same bits. A reader that has missed a
row stops acknowledging that and every later row. Therefore no part of the
earliest missed row or later rows can be overwritten before replay. Check
partial returns, a partial change of destination and the case where a late
reader sees the last completed row of a short ring. Exercise forced misses
and validate every projection contribution against the independent
control.

## Host model

Use 231 visits in the earlier projected pair or 248 in the short pair.
Take capacities of 3, 4, 5, 6 or 8 rows, and leads of 2, 4, 6 or 8. For
each of sixteen timings and every possible failure position on the
independent group, let the sixteen writers see different counts of
returned reads. Check every slot and every successful read by column,
including the alternating K order and the actual publication word
assembled by sixteen additions. Some runs impose an extra restriction on
reuse, disallowing alternating or randomly selected columns. These checks
cover an even weaker condition than required of the device implementation,
which can also omit an acknowledgement on the last successful row if the
next one has already missed. A producer can reclaim an older slot only
after all users of that slot finished. Even if a later row mapped to a
permanent overflow location, completing its reads implies the earlier
reads have finished on every block.

```
g++ -std=c++17 -Wall -Wextra -O3 flat99.cpp -o flat99 && ./flat99
9424224 mixed rows, 150720 cases 35393280 rows 94401372 reused 459351204 overflow 495388352 consumer checks 19840958 replayed 560 complete OK
```

The published word is the count in bits 0 to 7, with the destinations in
bits 8 to 23. The 16 releases cannot carry out of the low byte. Higher
bits have distinct senders. Use a single shared word at the unused head
barrier offset on each producer for the decision, issued from the second
warpgroup. A block barrier after a later pair of matrix commits makes the
choice visible before any store. The existing publication barrier on the
next step zero separates that shared load from the next update. Initial
slots and final unshared rows use their direct addresses. A reader
acknowledges at step 15 from thread zero, or at 14 after also acquiring
the last stage. A miss can suppress a credit for a good row, which only
disables reuse. Bounded acquisition and post-join replay give the same
no-wait guarantee for the cooperative launch as before.

## Cases

Use the [short pair](shortprojection.md) sc95h with 248 visits for a
through h. Test capacities 4, 3, 5, 6, 8 on a through e. Read returns
during matrix step 8 and share the decision at 12. On f and g take the
count at 4 or 10 and synchronize at 14. On h use the earlier
acknowledgement at 14. On i through n start with the [longer
pair](sideprojection.md) rf85h with 231 visits. Test capacities 4, 3, 5,
6, 4 and 8 respectively, with m using the earlier acknowledgement. For o
through r use the [four-block pair](fourprojection.md) fh98i with two rows
at once. Test the default, the 10 and 14 decision, the earlier
acknowledgement and dispatching the four-block group first.

On u through z use the short schedule. Allow reuse of even columns only in
u, and alternating sets of eight in v and w. v forces block 13 to miss on
visit 132. w, x, y and z use the same forced misses as in the short pair.
Require all published counts, valid masks and prior returns on every
reused column. No missed row can have a complete return count. Compare all
25952256 bytes.

CUDA 12.8.93, same flags as the short pair. No spills, C751 warnings or
polling issues in the disassembly checks. All 24 main kernels use 158
registers. Side and replay use 156 to 160. The separate short launches use
156 to 160 and 154 to 155 in the 18 modules with these launches.

## Checks on device

On the same [NVL](shortworker.md) as the [four-block
comparisons](fourprojection.md), stock H100 NVL at default 310 W, driver
595.112.07, EPYC 9374F 32-Core, 2026-12-19 UTC. The probe selected
0124563. All 636 entries agreed for both inputs. All 30 cases agreed for
two inputs under Compute Sanitizer with zero errors and another five
inputs in direct launches. The repeated cases cover each layout and an
extra check on mixed row placement. The table shows counts per call. Last
two columns are medians, for rows with mixed locations and rows with all
sixteen acknowledgements.

```
args=(prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98i_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for k in cs99a cs99b cs99c cs99d cs99e cs99f cs99g cs99h cs99i cs99j cs99k cs99l cs99m cs99n cs99o cs99p cs99q cs99r; do args+=("${k}_${o}_8_0"); done
done
VERIFY=1 RAND=997392 timeout -k2 99 /workspace/scope/rd99 1 1 1 "${args[@]}"
VERIFY=1 RAND=994407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd99 1 1 1 prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98i_0124563_8_0 cs99a_0124563_8_0 cs99b_0124563_8_0 cs99c_0124563_8_0 cs99d_0124563_8_0 cs99e_0124563_8_0 cs99f_0124563_8_0 cs99g_0124563_8_0 cs99h_0124563_8_0 cs99i_0124563_8_0 cs99j_0124563_8_0 cs99k_0124563_8_0 cs99l_0124563_8_0 cs99m_0124563_8_0 cs99n_0124563_8_0 cs99o_0124563_8_0 cs99p_0124563_8_0 cs99q_0124563_8_0 cs99r_0124563_8_0 cs99u_0124563_8_0 cs99v_0124563_8_0 cs99w_0124563_8_0 cs99x_0124563_8_0 cs99y_0124563_8_0 cs99z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=995045 timeout -k2 50 /workspace/scope/rd99 1 4 1 prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98i_0124563_8_0 cs99a_0124563_8_0 cs99b_0124563_8_0 cs99c_0124563_8_0 cs99d_0124563_8_0 cs99e_0124563_8_0 cs99f_0124563_8_0 cs99g_0124563_8_0 cs99h_0124563_8_0 cs99i_0124563_8_0 cs99j_0124563_8_0 cs99k_0124563_8_0 cs99l_0124563_8_0 cs99m_0124563_8_0 cs99n_0124563_8_0 cs99o_0124563_8_0 cs99p_0124563_8_0 cs99q_0124563_8_0 cs99r_0124563_8_0 cs99u_0124563_8_0 cs99v_0124563_8_0 cs99w_0124563_8_0 cs99x_0124563_8_0 cs99y_0124563_8_0 cs99z_0124563_8_0
```

### All layouts

| Test | Trials | Retry min | Max | Reused columns min | Median | Max | Mixed rows | Returned |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cs99a | 70 | 0 | 0 | 3115 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99b | 70 | 0 | 0 | 1024 | 1656.0 | 3476 | 1.0 | 246.0 |
| cs99c | 70 | 0 | 0 | 2479 | 3856.0 | 3856 | 0.0 | 246.0 |
| cs99d | 70 | 0 | 0 | 3015 | 3840.0 | 3840 | 0.0 | 246.0 |
| cs99e | 70 | 0 | 0 | 3808 | 3808.0 | 3808 | 0.0 | 246.0 |
| cs99f | 70 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99g | 70 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99h | 70 | 0 | 0 | 3328 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99i | 70 | 0 | 0 | 1331 | 2321.5 | 3428 | 1.0 | 229.0 |
| cs99j | 70 | 0 | 0 | 496 | 758.5 | 1510 | 0.0 | 229.0 |
| cs99k | 70 | 0 | 0 | 1248 | 1632.0 | 2518 | 0.0 | 229.0 |
| cs99l | 70 | 0 | 0 | 1552 | 2129.0 | 2511 | 1.0 | 229.0 |
| cs99m | 70 | 0 | 0 | 1568 | 3507.0 | 3600 | 0.0 | 229.0 |
| cs99n | 70 | 0 | 0 | 3536 | 3536.0 | 3536 | 0.0 | 229.0 |
| cs99o | 70 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99p | 70 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99q | 70 | 0 | 0 | 2999 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99r | 70 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |


### Memory check

| Test | Trials | Retry min | Max | Reused columns min | Median | Max | Mixed rows | Returned |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cs99a | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99b | 2 | 0 | 0 | 3888 | 3888.0 | 3888 | 0.0 | 246.0 |
| cs99c | 2 | 0 | 0 | 3856 | 3856.0 | 3856 | 0.0 | 246.0 |
| cs99d | 2 | 0 | 0 | 3840 | 3840.0 | 3840 | 0.0 | 246.0 |
| cs99e | 2 | 0 | 0 | 3808 | 3808.0 | 3808 | 0.0 | 246.0 |
| cs99f | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99g | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99h | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99i | 2 | 0 | 0 | 3600 | 3600.0 | 3600 | 0.0 | 229.0 |
| cs99j | 2 | 0 | 0 | 3616 | 3616.0 | 3616 | 0.0 | 229.0 |
| cs99k | 2 | 0 | 0 | 3584 | 3584.0 | 3584 | 0.0 | 229.0 |
| cs99l | 2 | 0 | 0 | 3568 | 3568.0 | 3568 | 0.0 | 229.0 |
| cs99m | 2 | 0 | 0 | 3600 | 3600.0 | 3600 | 0.0 | 229.0 |
| cs99n | 2 | 0 | 0 | 3536 | 3536.0 | 3536 | 0.0 | 229.0 |
| cs99o | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99p | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99q | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99r | 2 | 0 | 0 | 3872 | 3872.0 | 3872 | 0.0 | 246.0 |
| cs99u | 2 | 0 | 0 | 1936 | 1936.0 | 1936 | 242.0 | 246.0 |
| cs99v | 2 | 116 | 116 | 1032 | 1032.0 | 1032 | 129.0 | 129.0 |
| cs99w | 2 | 1 | 1 | 0 | 0.0 | 0 | 0.0 | 238.0 |
| cs99x | 2 | 244 | 244 | 0 | 0.0 | 0 | 0.0 | 0.0 |
| cs99y | 2 | 0 | 0 | 0 | 0.0 | 0 | 0.0 | 244.0 |
| cs99z | 2 | 111 | 111 | 0 | 227.0 | 454 | 1.5 | 130.0 |


### Direct

| Test | Trials | Retry min | Max | Reused columns min | Median | Max | Mixed rows | Returned |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cs99a | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99b | 5 | 0 | 0 | 1072 | 1520 | 1664 | 0 | 246 |
| cs99c | 5 | 0 | 0 | 3065 | 3856 | 3856 | 0 | 246 |
| cs99d | 5 | 0 | 0 | 3680 | 3840 | 3840 | 0 | 246 |
| cs99e | 5 | 0 | 0 | 3808 | 3808 | 3808 | 0 | 246 |
| cs99f | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99g | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99h | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99i | 5 | 0 | 0 | 1672 | 2784 | 3023 | 1 | 229 |
| cs99j | 5 | 0 | 0 | 687 | 800 | 1983 | 1 | 229 |
| cs99k | 5 | 0 | 0 | 1504 | 1696 | 1884 | 1 | 229 |
| cs99l | 5 | 0 | 0 | 1905 | 2212 | 2272 | 0 | 229 |
| cs99m | 5 | 0 | 0 | 3600 | 3600 | 3600 | 0 | 229 |
| cs99n | 5 | 0 | 0 | 3536 | 3536 | 3536 | 0 | 229 |
| cs99o | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99p | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99q | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99r | 5 | 0 | 0 | 3872 | 3872 | 3872 | 0 | 246 |
| cs99u | 5 | 0 | 0 | 1936 | 1936 | 1936 | 242 | 246 |
| cs99v | 5 | 116 | 116 | 1032 | 1032 | 1032 | 129 | 129 |
| cs99w | 5 | 1 | 1 | 0 | 0 | 0 | 0 | 238 |
| cs99x | 5 | 244 | 244 | 0 | 0 | 0 | 0 | 0 |
| cs99y | 5 | 0 | 0 | 0 | 0 | 0 | 0 | 244 |
| cs99z | 5 | 111 | 111 | 0 | 0 | 0 | 0 | 130 |

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1670.5 TOPS. No CPU samples.

`RAND=990573 timeout -k3 63 /workspace/scope/rd54 18 16 1 sc95h_0124563_8_0 rf85h_0124563_8_0 cs99a_0124563_8_0 cs99i_0124563_8_0 cs99h_0124563_8_0 cs99m_0124563_8_0 cs99g_0124563_8_0`

158 samples, 1012.5 MHz, 308.40 W, 67 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cs99h_0124563_8_0 | 1005.62 | 60.20 | 3.90 | +0.250 | 0.170 |
| cs99i_0124563_8_0 | 1000.96 | 59.92 | 6.01 | +0.076 | 0.218 |
| cs99a_0124563_8_0 | 1006.14 | 60.23 | 3.44 | +0.010 | 0.590 |
| sc95h_0124563_8_0 | 1001.22 | 59.94 | 4.82 | +0.000 | 0.000 |
| cs99g_0124563_8_0 | 1003.75 | 60.09 | 4.44 | -0.013 | 0.627 |
| cs99m_0124563_8_0 | 1002.19 | 59.99 | 2.84 | -0.079 | 0.452 |
| rf85h_0124563_8_0 | 999.96 | 59.86 | 1.98 | -0.382 | 0.291 |

The pilot had spreads as high as 6.01 percent and a maximum estimated gain
of 0.250% relative to sc95h. Repeat on a second card, including all 18
versions that do not deliberately modify the completion order or force
misses. Recheck all positions before using another layout.

## Second device

Same H100 NVL as the [paired worker control](pairedworker.md) above 974
TOPS. CUDA 12.8.93, driver 595.112.07, 310 W default. Every one of the 636
configurations agreed on both inputs using the same array of arguments as
the first check. Across 1,260 observations none needed a retry. The layout
probe chose 0124563 ten times out of ten, median 110.3 µs versus 13.24%
longer for 4051236.

```
/workspace/scope/weights8 10 6 997537 1 48
VERIFY=1 RAND=995910 timeout -k2 99 /workspace/scope/rd99 1 1 1 "${args[@]}"
```

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1670.5 TOPS. No CPU samples.

`RAND=996430 timeout -k3 177 /workspace/scope/rd54 18 16 1 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98i_0124563_8_0 cs99a_0124563_8_0 cs99b_0124563_8_0 cs99c_0124563_8_0 cs99d_0124563_8_0 cs99e_0124563_8_0 cs99f_0124563_8_0 cs99g_0124563_8_0 cs99h_0124563_8_0 cs99i_0124563_8_0 cs99j_0124563_8_0 cs99k_0124563_8_0 cs99l_0124563_8_0 cs99m_0124563_8_0 cs99n_0124563_8_0 cs99o_0124563_8_0 cs99p_0124563_8_0 cs99q_0124563_8_0 cs99r_0124563_8_0`

515 samples, 1020.0 MHz, 307.96 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cs99g_0124563_8_0 | 995.59 | 59.60 | 0.98 | +0.641 | 0.094 |
| cs99h_0124563_8_0 | 994.54 | 59.54 | 1.62 | +0.518 | 0.231 |
| cs99n_0124563_8_0 | 994.98 | 59.56 | 1.07 | +0.503 | 0.130 |
| cs99q_0124563_8_0 | 994.28 | 59.52 | 0.85 | +0.475 | 0.099 |
| cs99m_0124563_8_0 | 993.71 | 59.49 | 1.76 | +0.470 | 0.107 |
| cs99a_0124563_8_0 | 993.90 | 59.50 | 1.44 | +0.450 | 0.146 |
| cs99f_0124563_8_0 | 992.43 | 59.41 | 1.09 | +0.345 | 0.070 |
| cs99p_0124563_8_0 | 992.22 | 59.40 | 1.11 | +0.277 | 0.093 |
| sc95h_0124563_8_0 | 991.83 | 59.37 | 0.95 | +0.277 | 0.043 |
| cs99c_0124563_8_0 | 991.22 | 59.34 | 1.06 | +0.276 | 0.100 |
| cs99e_0124563_8_0 | 991.43 | 59.35 | 1.42 | +0.262 | 0.145 |
| cs99r_0124563_8_0 | 990.63 | 59.30 | 1.86 | +0.254 | 0.203 |
| cs99d_0124563_8_0 | 991.63 | 59.36 | 1.46 | +0.241 | 0.146 |
| cs99o_0124563_8_0 | 989.93 | 59.26 | 0.91 | +0.221 | 0.097 |
| cs99i_0124563_8_0 | 990.05 | 59.27 | 1.52 | +0.215 | 0.143 |
| sc95a_0124563_8_0 | 989.81 | 59.25 | 1.14 | +0.201 | 0.106 |
| cs99b_0124563_8_0 | 990.69 | 59.30 | 1.19 | +0.152 | 0.092 |
| cs99j_0124563_8_0 | 991.08 | 59.33 | 1.10 | +0.117 | 0.143 |
| rf85h_0124563_8_0 | 990.73 | 59.31 | 1.37 | +0.094 | 0.196 |
| rf85a_0124563_8_0 | 988.75 | 59.19 | 1.55 | +0.000 | 0.000 |
| cs99l_0124563_8_0 | 988.11 | 59.15 | 1.35 | -0.052 | 0.042 |
| fh98i_0124563_8_0 | 988.50 | 59.17 | 0.87 | -0.062 | 0.105 |
| cs99k_0124563_8_0 | 988.27 | 59.16 | 1.44 | -0.132 | 0.072 |

## Repeat against sc95h

`RAND=992784 timeout -k3 118 /workspace/scope/rd54 26 24 1 sc95h_0124563_8_0 rf85a_0124563_8_0 cs99g_0124563_8_0 cs99h_0124563_8_0 cs99m_0124563_8_0 cs99n_0124563_8_0 cs99q_0124563_8_0`

326 samples, 1020.0 MHz, 307.89 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cs99g_0124563_8_0 | 998.71 | 59.79 | 1.46 | +0.348 | 0.102 |
| cs99m_0124563_8_0 | 998.42 | 59.77 | 1.45 | +0.303 | 0.135 |
| cs99h_0124563_8_0 | 997.97 | 59.74 | 1.97 | +0.259 | 0.121 |
| cs99n_0124563_8_0 | 997.03 | 59.68 | 2.32 | +0.249 | 0.118 |
| cs99q_0124563_8_0 | 995.06 | 59.57 | 1.46 | +0.007 | 0.124 |
| sc95h_0124563_8_0 | 995.22 | 59.58 | 1.29 | +0.000 | 0.000 |
| rf85a_0124563_8_0 | 993.65 | 59.48 | 1.79 | -0.209 | 0.116 |

## Decision

The strongest repeated version was cs99g, with the column check at step 10
and the result distributed at step 14. It improved on rf85a by 0.641% in
the screen with a standard error of 0.094 percentage points. The longer
comparison put cs99g ahead of the stronger sc95h by 0.348%, SE 0.102. The
effect for q disappeared, and m, h and n had smaller gains with larger
uncertainty. Keep g as a candidate and n as a longer-schedule comparison.
A complete worker still needs to demonstrate that recovery and publication
work together and that the gain survives the other layers.
