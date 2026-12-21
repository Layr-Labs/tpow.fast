# Vector load for the next set of starting accumulators

## Before changes, 2026-12-19 UTC

The ordinary epilogue still writes 128 individual 32-bit constants per
thread in between retiring the dot product and submitting the first new
one. The prior [single tensor instruction](frontier.md) for all 128 words
took too many cycles. Try loading two or four copies with one instruction
via an aligned broadcast from constant or shared storage. All groups need
the same 0x150000 integer. Even a 100 cycle reduction at a row turn could
improve an ordinary product by 0.2%. Shared and constant load bandwidth,
instruction scheduling around the bias and moves imposed by register
allocation can outweigh that. Check the encoding, barriers, spill and
cycle counts before trying the projection or worker.

The first disassembly of zl76s showed one LDS.128 in the ordinary main
kernel, g had four LDG.E.128 instructions and c had no vector constant
loads. All three still have 128 or more instruction operands equal to the
starting offset including the first iteration. The assembler can reuse the
loaded words across the following groups. Also test a volatile shared
source and a 512-byte table in constant and read-only global memory with
distinct offsets filled once during setup. These versions should need less
scalar copy traffic.

## Cases

CUDA 12.8.93, same build options as in [twophases.md](twophases.md), with
the ordinary four-row control vb1 as zl76v. Only the epilogue for regular
products was in scope. For shared loads, thread zero sets four words in
the unused last 16 bytes of the shared allocation before the original
cluster rendezvous. Constant and global table versions use
cudaMemcpyToSymbol during setup. These are independent of all requests.

Compare encoded words for the main 4 by 4 kernel including the initial
reset of 128 registers. Numbers below are static instructions and
registers. For equal words from alternate source locations, select one for
timing. No C751 warnings. Exclude r with loads and stores from spills on
the three tested geometries. It tried the same table as p with loads after
each group of four words. The maximum stack was 48 bytes and the largest
reported spill store and load counts were 36 and 40 bytes. The other
versions passed the stack and spill checks.

| Version | Instructions | Registers | Reset |
|---|---:|---:|---|
| v | 1528 | 155 | Scalar immediates |
| s, a, b | 1528 | 155 | Shared, 4 words, collapsed to one LDS.128 |
| t | 1536 | 155 | Shared, 2 words, one more LDS.64 |
| c, d, e | 1528 | 155 | Constant, 4 words |
| k | 1528 | 155 | Constant, 2 words |
| j | 1528 | 155 | First half shared, second half immediate |
| n | 1528 | 155 | First half constant, second half immediate |
| g | 1520 | 157 | Global, 4 words, four LDG.E.128 |
| x, y, z | 1440 | 157 | Volatile shared, 32 LDS.128 |
| m | 1472 | 157 | Volatile shared, 64 additional LDS.64 |
| f, h, u, w | 1600 | 155 | Distinct constant addresses |
| p | 1432 | 158 | Distinct global addresses, 32 LDG.E.128, after every 32 results |
| q | 1432 | 156 | Same loads as p after all 128 results |

The 310 W NVL and the measured baseline are in
[projectionworker.md](projectionworker.md). With multistream graph capture
and layout 4012356 from [the two phases](twophases.md), all twelve
distinct changes and the control agreed over three full fresh inputs and
the additional memory check. Memcheck reported no errors.

```
VERIFY=1 RAND=767211 timeout -k2 28 /workspace/scope/rd9 1 3 0 zl76v_4012356_8_0 zl76s_4012356_8_0 zl76c_4012356_8_0 zl76g_4012356_8_0 zl76t_4012356_8_0 zl76k_4012356_8_0 zl76j_4012356_8_0 zl76n_4012356_8_0 zl76f_4012356_8_0 zl76x_4012356_8_0 zl76p_4012356_8_0 zl76q_4012356_8_0 zl76m_4012356_8_0
VERIFY=1 RAND=769338 timeout -k2 45 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd9 1 1 0 zl76v_4012356_8_0 zl76s_4012356_8_0 zl76c_4012356_8_0 zl76g_4012356_8_0 zl76t_4012356_8_0 zl76k_4012356_8_0 zl76j_4012356_8_0 zl76n_4012356_8_0 zl76f_4012356_8_0 zl76x_4012356_8_0 zl76p_4012356_8_0 zl76q_4012356_8_0 zl76m_4012356_8_0
```

## Results

Single ordinary product with the bias and output transformations. Timed
using CUDA events on the complete three-stream graph. Rates and spread are
for that product only. The change is the mean ratio of paired sums against
zl76v less one, expressed as a percent. SE is in percentage points. No CPU
accounting. Each timed job also compares output checksums on
initialization.

`RAND=768617 timeout -k3 71 /workspace/scope/rd9 27 20 0 zl76v_4012356_8_0 zl76s_4012356_8_0 zl76c_4012356_8_0 zl76g_4012356_8_0 zl76t_4012356_8_0 zl76k_4012356_8_0 zl76j_4012356_8_0 zl76n_4012356_8_0 zl76f_4012356_8_0 zl76x_4012356_8_0 zl76p_4012356_8_0 zl76q_4012356_8_0 zl76m_4012356_8_0`

267 samples, 975.0 MHz, 308.67 W, 56 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| zl76s_4012356_8_0 | 1003.07 | 60.05 | 1.75 | +0.118 | 0.172 |
| zl76c_4012356_8_0 | 1004.81 | 60.15 | 4.17 | +0.065 | 0.257 |
| zl76v_4012356_8_0 | 1002.58 | 60.02 | 1.41 | +0.000 | 0.000 |
| zl76t_4012356_8_0 | 1004.85 | 60.15 | 2.81 | -0.047 | 0.143 |
| zl76n_4012356_8_0 | 998.21 | 59.75 | 2.11 | -0.158 | 0.117 |
| zl76f_4012356_8_0 | 1002.56 | 60.02 | 2.98 | -0.158 | 0.181 |
| zl76k_4012356_8_0 | 998.30 | 59.76 | 2.86 | -0.267 | 0.270 |
| zl76g_4012356_8_0 | 998.90 | 59.80 | 1.25 | -0.293 | 0.152 |
| zl76j_4012356_8_0 | 998.54 | 59.78 | 2.89 | -0.344 | 0.299 |
| zl76x_4012356_8_0 | 992.35 | 59.40 | 2.09 | -0.720 | 0.215 |
| zl76m_4012356_8_0 | 991.95 | 59.38 | 2.27 | -0.745 | 0.251 |
| zl76q_4012356_8_0 | 975.15 | 58.37 | 3.42 | -1.904 | 0.225 |
| zl76p_4012356_8_0 | 972.82 | 58.24 | 4.16 | -2.026 | 0.342 |

Only the common shared and common constant sources were above zero by
paired differences, both by less than their standard errors. The model
with the fewest instructions lost at least 1.9%. Repeat the two leaders,
scalar reference and the 32-load shared version with longer back-to-back
timings.

`RAND=762326 timeout -k3 87 /workspace/scope/rd9 68 34 0 zl76v_4012356_8_0 zl76s_4012356_8_0 zl76c_4012356_8_0 zl76x_4012356_8_0`

338 samples, 960.0 MHz, 308.80 W, 57 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| zl76x_4012356_8_0 | 993.02 | 59.44 | 1.23 | +0.025 | 0.058 |
| zl76v_4012356_8_0 | 992.98 | 59.44 | 1.33 | +0.000 | 0.000 |
| zl76c_4012356_8_0 | 992.56 | 59.42 | 1.35 | -0.003 | 0.094 |
| zl76s_4012356_8_0 | 993.04 | 59.45 | 1.92 | -0.065 | 0.071 |

Revert all. After 17 mirrored pairs, neither the common nor volatile
shared source gained more than 0.025% and the constant source was
essentially tied. Removing 88 static instructions with the 32 volatile
shared loads had no significant throughput benefit relative to the scalar
version. The slower first result for the volatile source also did not
repeat. Do not extend these changes to the projection.
