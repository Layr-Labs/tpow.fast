# Three regular producers with the other inputs ready

## Hypothesis before changes, 2026-12-18

In [six.md](six.md) three producer pairs could supply
an additional pair of readers. However, sharing the
producers between groups with different cadence made
the original six-slot ring slower. More slots reduced
the wait but hurt the measured rate. The diagnostics
showed 43,400 cycles of active work per pair and
54,200 cycles per reader tile. The subgroup handling
four-row assignments needs two new bands per step
and the two-row assignments need one. Instead of
interleaving two additional streams, have each producer
always generate one of the three regular bands. Then
each of the six producers does exactly one job per
ordinary step. Keep the two-slot lookahead for each
pair and test earlier returns as in credits.md. Target
50,000 cycles per regular iteration, close to the
floor for the normal matrix product.

Move the remaining 34 and 8 bands into an embedding
pass using two waves of 63 pairs ahead of the
cooperative part. There are 42 bands of 384 rows,
or 126 jobs of 128 rows. Each of the 10 readers
can now run with no inter-block gate. Compare with
the same pass on all 120 bands outside the main
cooperative input. The latter uses 360 jobs, for
example six waves of 60 pairs. It also removes
the embedding from the 20-block side launch.
A first-layer speedup around 1% would justify the
larger activation footprint. Preserve the checker for
the role assignment and extend the slot model to the
precomputed portion of the activation buffer.

### Static tests

```sh
g++ -std=c++17 -DQUAD=1 -O3 -Wall -Wextra check25.cpp -o check25 && ./check25
g++ -std=c++17 -O3 -Wall -Wextra dag25.cpp -o dag25 && ./dag25
python3 ../poll19.py vn*.sass
```

All eight distinct schedules used the checks from
six.md, extended for these slots. The precomputed
bands have unique addresses, starting directly after
the main six slots. When the precomputation includes
the side path, its base pointer also accounts for
the 42 supplemental bands in the default case.
The model checked each panel of each 128-row job
and both column blocks, in addition to the coverage,
reuse, peer and address checks from six.md. All
eight cases passed 840 assignments, 14,192,640
output tiles and 227,082,240 stages each. Each
directed graph test completed for all 35 orders.
CUDA device compiler as in firstside.md. No spills,
C751 warnings or matches in the limited polling
test. The cooperative kernel used 168 registers and
the side kernel 158 or 159.

The default vn0 precomputes the 42 bands in two
waves with 63 pairs. The last two readers in the
cooperative part share weights. Changes are

| Code | Difference |
|---|---|
| vn1 | Share activations on this pair |
| vn2 | Poll on lane zero and reconverge |
| vn3 | Overlap input generation and waiting for earlier readers |
| vn4 | Return credits after both commits at step 14 |
| vn5, vn6 | Combine vn3 and vn4 with return in group zero or one |
| vn7–9 | Precompute side inputs on vn0, vn1 and vn5 with 60 pairs |
| vn10, vn11 | Six bands on the narrow pair, with 60 pairs for the prefill, with vn0 or vn3 |
| vn12 | Nine main slots |
| vn13 | 135 main steps, 33 extra bands, 62 pairs in prefill |
| vn14 | Also precompute side inputs on vn13 |
| vn15 | Combine vn13 with vn5 |

### Device tests

Hardware, driver and worker control in
[firstside.md](firstside.md). Same conventions
for isolated measurements.

```sh
VERIFY=1 RAND=99531 timeout -k2 37 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 vn0_0124563_8_0 vn1_0124563_8_0 vn2_0124563_8_0 vn3_0124563_8_0 vn4_0124563_8_0 vn5_0124563_8_0 vn6_0124563_8_0 vn7_0124563_8_0 vn8_0124563_8_0 vn9_0124563_8_0 vn10_0124563_8_0 vn11_0124563_8_0 vn12_0124563_8_0 vn13_0124563_8_0 vn14_0124563_8_0 vn15_0124563_8_0
```

All 16 variants had the initial checksum
`11baea8860df21ba` and agreed with ua0 on every
byte of the 12 additional 830,472,192-byte outputs.

`RAND=11894 timeout -k3 78 /workspace/scope/rd11 28 16 0 ua0_0124563_8_0 vn0_0124563_8_0 vn1_0124563_8_0 vn2_0124563_8_0 vn3_0124563_8_0 vn4_0124563_8_0 vn5_0124563_8_0 vn6_0124563_8_0 vn7_0124563_8_0 vn8_0124563_8_0 vn9_0124563_8_0 vn10_0124563_8_0 vn11_0124563_8_0 vn12_0124563_8_0 vn13_0124563_8_0 vn14_0124563_8_0 vn15_0124563_8_0`

317 sensor samples for the job, median 975.0 MHz, median 308.56 W, maximum 64.0 °C, mask 0x4. Checksum `0a97f080d93d9ebf`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 957.22 | 57.30 | 2.37 | +0.000 | 0.000 |
| 1 | vn0_0124563_8_0 | 944.92 | 56.57 | 2.75 | -1.016 | 0.203 |
| 1 | vn1_0124563_8_0 | 946.58 | 56.66 | 2.16 | -0.833 | 0.124 |
| 1 | vn2_0124563_8_0 | 944.57 | 56.54 | 3.59 | -1.207 | 0.184 |
| 1 | vn3_0124563_8_0 | 942.82 | 56.44 | 2.75 | -1.508 | 0.167 |
| 1 | vn4_0124563_8_0 | 943.90 | 56.50 | 1.78 | -1.098 | 0.193 |
| 1 | vn5_0124563_8_0 | 944.05 | 56.51 | 3.04 | -1.217 | 0.212 |
| 1 | vn6_0124563_8_0 | 943.34 | 56.47 | 2.86 | -1.214 | 0.196 |
| 1 | vn7_0124563_8_0 | 940.69 | 56.31 | 3.11 | -1.298 | 0.240 |
| 1 | vn8_0124563_8_0 | 948.65 | 56.79 | 3.28 | -0.538 | 0.303 |
| 1 | vn9_0124563_8_0 | 941.97 | 56.39 | 3.64 | -1.195 | 0.200 |
| 1 | vn10_0124563_8_0 | 945.46 | 56.60 | 3.00 | -0.943 | 0.295 |
| 1 | vn11_0124563_8_0 | 947.53 | 56.72 | 2.58 | -0.791 | 0.189 |
| 1 | vn12_0124563_8_0 | 919.71 | 55.06 | 6.55 | -3.803 | 0.421 |
| 1 | vn13_0124563_8_0 | 935.76 | 56.02 | 4.08 | -1.714 | 0.319 |
| 1 | vn14_0124563_8_0 | 946.70 | 56.67 | 2.58 | -0.886 | 0.262 |
| 1 | vn15_0124563_8_0 | 943.73 | 56.49 | 2.99 | -1.365 | 0.285 |

Revert all variants. The precomputed supplemental
inputs allow a simple producer loop but the overall
time, including the additional launch, is longer.
The closest result was vn8 at -0.538%, SE 0.303.
The test with nine main slots lost 3.803% despite
a shorter longest path in the dependency graph
(138 versus 272 events for vn0).

The [additional device checks](innerorder.md) on
vn0–2, vn5–7, vn12 and vn15 passed memcheck. Each
complete result matched the reference in that test.

