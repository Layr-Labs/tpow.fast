# Extra capacity between the first two layers, 2026-12-19 UTC

## Hypothesis before editing

The [projection capacity tests](deeperrows.md) found an improvement
of 0.583% for 22 columns at 700 W. [Moving the opening waits
earlier](openacquire.md) had a similar high sensitivity to the
placement of the return. Test increasing the capacity of the
two fast rows in sc94i. They use 20 slots, a lead of one and
two clusters of eight columns. They compete for space with the
embedding inputs and the slow H2 rows. Earlier 20 versus
32 comparisons predate the change to 256 steps and the smaller
rolling storage for the other paths. Saving 300 cycles per step
on the opening pair would be worth 48 microseconds at 1.6 GHz.

Use the same visit order in the fast readers and allocate
16D+L slots where D is the number of row steps until the
first overwrite and L is even. Return during 14-L after
verifying 15-L. Keep the 16 return messages from each row
and the 384-thread publication on the following tile.
For two complete rows also compare a nonrotating representation
indexed in the natural order so neither the writer nor the reader
needs to permute the column number. Retain the slow path at
offset 432 and the two independent paths. For embeddings keep
four slots initially and then test six with the smaller capacities.
The earlier estimates in [the opening timing](shortcycles.md)
were at 310 W, and the 700 W profile also showed sensitivity in
the last four blocks. Bound the changes by those two costs.

## Cases

The stage graph models the embedding, producers, fast and slow
consumers. The two independent groups have bounded polling and
no producer waits for them. The 37,120 events sorted in all
cases. For 255 steps of the fast path, check both 128-byte
panels in each of 16 columns of both row ranks. Every previous
owner of a panel was retired on an earlier iteration or was
read by visit 15-L. All storage remained in [424,432).
A natural order stores columns numerically, the others store
in the following reader's XOR order. E is the number of input slots.

| Case | D | L | E | Natural | Events | Waits | Physical panels | Iterated overwrites |
|---|---:|---:|---:|---|---:|---:|---:|---:|
| do112a | 1 | 6 | 4 | no | 37120 | 1391 | 88 | 16232 |
| do112b | 1 | 8 | 4 | no | 37120 | 1391 | 96 | 16224 |
| do112c | 1 | 10 | 4 | no | 37120 | 1391 | 104 | 16216 |
| do112d | 1 | 12 | 4 | no | 37120 | 1391 | 112 | 16208 |
| do112e | 1 | 14 | 4 | no | 37120 | 1391 | 120 | 16200 |
| do112f | 2 | 0 | 4 | no | 37120 | 1390 | 128 | 16192 |
| do112g | 2 | 4 | 4 | no | 37120 | 1390 | 144 | 16176 |
| do112h | 2 | 8 | 4 | no | 37120 | 1390 | 160 | 16160 |
| do112i | 3 | 0 | 4 | no | 37120 | 1389 | 192 | 16128 |
| do112j | 4 | 0 | 4 | no | 37120 | 1388 | 256 | 16064 |
| do112k | 2 | 0 | 4 | yes | 37120 | 1390 | 128 | 16192 |
| do112l | 3 | 0 | 4 | yes | 37120 | 1389 | 192 | 16128 |
| do112m | 1 | 6 | 6 | no | 37120 | 1390 | 88 | 16232 |
| do112n | 1 | 8 | 6 | no | 37120 | 1390 | 96 | 16224 |
| do112o | 2 | 0 | 6 | no | 37120 | 1389 | 128 | 16192 |

## Compiler and resource checks

Compiled with CUDA 12.8.93, CUTLASS v3.9.2, worker and solver include
paths. Command flags were `nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo
--expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared
--cudart shared`. The main paired kernel used 162 to 168 registers.
The builds were free of stack spills and WGMMA serialization.
Scanning disassembly from CUDA 13.4.92 cuobjdump -sass for the
main, side and recovery kernels found no
suspect overwrites of live uniform registers on divergent
polling paths.

## Device checks

NVIDIA H100 80GB HBM3 at its stock 700 W, driver 595.112.07, Xeon Platinum
8480+. Development tests only. Initial control from the unmodified solver
on CUDA 13.4.92, using `REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80
python3 -u /workspace/mirror.py orig`. Both calls passed. Median 1,661.094
TOPS or 83.94% of nominal peak, spread 0.114%, 1,620 MHz, 698.52 W, 60 °C
maximum, mask 0x4, maximum 1.7389 CPU cores. The assignment sweep `timeout
-k3 62 /workspace/scope/weights8 10 6 1117537 1 48` picked 4012536 on all
ten rounds.

```
VERIFY=1 DIRECT=1 RAND=1123564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd94 1 1 0 fepr0_0124563_8_0 sc94i_0124563_8_0 do112a_0124563_8_0 do112b_0124563_8_0 do112c_0124563_8_0 do112d_0124563_8_0 do112e_0124563_8_0 do112f_0124563_8_0 do112g_0124563_8_0 do112h_0124563_8_0 do112i_0124563_8_0 do112j_0124563_8_0 do112k_0124563_8_0 do112l_0124563_8_0 do112m_0124563_8_0 do112n_0124563_8_0 do112o_0124563_8_0
VERIFY=1 RAND=1127392 timeout -k2 95 /workspace/scope/rd94 1 1 0 fepr0_4012536_8_0 sc94i_4012536_8_0 $cases
```

For each of 35 assignments of three reader groups to seven
positions, fill the other four positions in increasing order
with 0123 and the reader positions with 456. Use modules
do112a, do112b, do112c, do112d, do112e, do112f, do112g, do112h, do112i,
do112j, do112k, do112l, do112m, do112n, do112o in order. Append an
underscore,
the seven digits and `_8_0` to each name and concatenate
the lists for all assignments. The memory checker reported
zero errors and all 527 grid entries passed comparison on
the initial input and a new one, checking
830,472,192 bytes on each.

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1979 TOPS.

`DIRECT=1 RAND=1128321 timeout -k3 135 /workspace/scope/rd55 18 16 0 sc94i_4012536_8_0 fepr0_4012536_8_0 do112a_4012536_8_0 do112b_4012536_8_0 do112c_4012536_8_0 do112d_4012536_8_0 do112e_4012536_8_0 do112f_4012536_8_0 do112g_4012536_8_0 do112h_4012536_8_0 do112i_4012536_8_0 do112j_4012536_8_0 do112k_4012536_8_0 do112l_4012536_8_0 do112m_4012536_8_0 do112n_4012536_8_0 do112o_4012536_8_0`

243 samples, 1575.0 MHz, 698.46 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_4012536_8_0 | 1603.76 | 81.04 | 2.28 | +0.619 | 0.089 |
| sc94i_4012536_8_0 | 1594.86 | 80.59 | 3.26 | +0.000 | 0.000 |
| do112a_4012536_8_0 | 1592.04 | 80.45 | 2.14 | -0.112 | 0.158 |
| do112b_4012536_8_0 | 1587.76 | 80.23 | 1.73 | -0.503 | 0.139 |
| do112g_4012536_8_0 | 1585.29 | 80.11 | 2.05 | -0.588 | 0.172 |
| do112k_4012536_8_0 | 1585.31 | 80.11 | 3.17 | -0.624 | 0.081 |
| do112d_4012536_8_0 | 1582.30 | 79.95 | 2.96 | -0.638 | 0.128 |
| do112c_4012536_8_0 | 1584.97 | 80.09 | 2.99 | -0.720 | 0.316 |
| do112i_4012536_8_0 | 1581.57 | 79.92 | 2.86 | -0.859 | 0.167 |
| do112l_4012536_8_0 | 1581.21 | 79.90 | 2.04 | -0.860 | 0.096 |
| do112f_4012536_8_0 | 1582.31 | 79.95 | 2.79 | -0.879 | 0.245 |
| do112j_4012536_8_0 | 1580.64 | 79.87 | 2.14 | -0.897 | 0.252 |
| do112h_4012536_8_0 | 1582.57 | 79.97 | 3.43 | -0.938 | 0.264 |
| do112e_4012536_8_0 | 1585.00 | 80.09 | 3.30 | -0.955 | 0.285 |
| do112n_4012536_8_0 | 1578.53 | 79.76 | 2.04 | -1.029 | 0.265 |
| do112m_4012536_8_0 | 1575.20 | 79.60 | 2.50 | -1.294 | 0.170 |
| do112o_4012536_8_0 | 1572.75 | 79.47 | 2.59 | -1.619 | 0.238 |

## Decision

Keep the opening at 20 columns. With 22, do112a was 0.112%
behind in this batch and 0.483% behind in the separate
[opening launch comparison](openingfour.md). There was no
evidence for the larger rings, a different row order or six
slots for the third rank. Larger capacity only helped the
[projection](paireddepth.md) in this experiment.
