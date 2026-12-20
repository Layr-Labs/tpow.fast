# Switching all clusters between products

## Prediction before changes, 2026-12-18

The [equal split](equalpair.md) uses both weight
matrices at the same time. The 32 MiB diagnostic
in [study.md](study.md) had poor results for
several allocations of clusters. Test a separate
way to keep the middle activation buffer small.
Use all seven large clusters on the same weights
and alternate every four iterations. At four
iterations, the intermediate ring is 21 MiB.
A fresh 16 MiB weight matrix each four steps
could still cost less than the write and subsequent
read of the intermediate. Compare groups of 8,
16 and 32 iterations to assess that tradeoff.
The intended saving is 0.6 to 1% on the pair.
Use the same independent 20 blocks as in the
equal split. Neither of the large launches waits
on any work scheduled in a different grid.

Keep every large cluster at 4 by 4, with both
half-panels to the same four recipients as in
the ordinary product. Over four iterations
clusters 0 to 3 visit bands 0 to 3 in their
respective quarters of the channels. Each of the
other three clusters is responsible for one
of the first three quarters on bands 4 to 6.
At step h+1 the cluster with quarter h, for
h equal to 0, 1 or 2, takes quarter 3 of its
previous band. This allows exactly one activation
reuse in four steps for those groups. Each
turn to a different layer must invalidate both
operands. Keep two biases permanently for clusters
0 to 3 and alternate bias banks on every step
for the remaining clusters. Verify all turns,
including both retained operands and the correct
layer of the bias.

A block in the last step of a producing phase
asks for the next input before it finishes
publishing this one. The first step in the
consuming phase therefore cannot include a
dependency on the last one. Check with an
explicit graph before using the GPU. Use a
fresh counter per logical row for each direction
and require every prior read before overwriting
any physical slot. Compare a compact region and
one large enough to keep all produced rows.

### Static checks

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 links37.cpp -o links37 && ./links37`

Take the same host checks as in equalpair.md.
Include which matrix and activation buffer is
read when checking the transfer addresses, and
which layer owns the currently selected bias.
Move the per-group dependency to its corresponding
layer on each iteration. In particular, even if a
reader asks for a future activation only after
returning a credit, a writer finishing one phase
still asks for the first activation of the next
before publication. Explicitly include that edge.
The resulting graph has 7 times 256 nodes.

The model checked 350 cases, 11,827,200 tiles,
189,235,200 stages and 73,830,400 peers. No
directed cycles. All weighted paths take 256
iterations in the idealized model. Test 4 to 128
iterations per phase, with the largest phase
simply doing the two layers in sequence. Also
change the K start of the three upper groups,
the K start of the second layer, whether to
retain the repeated X, the transfer policy and
the polling delay to understand the sensitivity
to weight contention. Six initial builds had
164 to 167 registers, no spills and no extra
waits before matrix instructions.

### Exact differences from the four-step version

| Name | Change |
|---|---|
| bf0 | Four iterations per phase, 28 rows in a cycle, stage 12 wait before reuse |
| bf1 | One release per block |
| bf2 | Eight iterations per phase |
| bf3 | Four-step unroll |
| bf4 | Prefetch two bias pairs, interleave offset reset with epilogue |
| bf5 | Four iterations, 896 rows, no overwrite |
| bf6, bf7, bf8, bf9 | Respectively 16, 32, 64 and 128 iterations per phase |
| bf10 | K starts at zero on all groups |
| bf11 | No retained input across turns |
| bf12 | Shift K on the second product by 16 panels |
| bf13, bf14 | Normal or high priority on reads of the second input |
| bf15 | Write-back stores in the main kernel |
| bf16 | Pause 32 ns when a credit is missing |

Apply the same development toolchains and test
protocol as in [equalpair.md](equalpair.md).

`DIRECT=1 RAND=37472 timeout -k3 69 /workspace/scope/rd23 10 12 0 pairfour_0124563_8_0 bf0_0124563_8_0 bf1_0124563_8_0 bf2_0124563_8_0 bf3_0124563_8_0 bf4_0124563_8_0 bf5_0124563_8_0 bf6_0124563_8_0 bf7_0124563_8_0 bf8_0124563_8_0 bf9_0124563_8_0 bf10_0124563_8_0 bf11_0124563_8_0 bf12_0124563_8_0 bf13_0124563_8_0 bf14_0124563_8_0 bf15_0124563_8_0 bf16_0124563_8_0`

182 samples, 960.0 MHz, 309.02 W, 55 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1020.92 | 61.11 | 4.57 | +0.000 | 0.000 |
| bf9_0124563_8_0 | 1009.57 | 60.44 | 3.19 | -1.517 | 0.505 |
| bf8_0124563_8_0 | 973.98 | 58.30 | 7.47 | -4.280 | 0.511 |
| bf7_0124563_8_0 | 970.34 | 58.09 | 6.24 | -4.832 | 0.520 |
| bf6_0124563_8_0 | 972.31 | 58.21 | 5.46 | -4.832 | 0.251 |
| bf2_0124563_8_0 | 971.29 | 58.14 | 4.58 | -5.050 | 0.351 |
| bf13_0124563_8_0 | 950.10 | 56.88 | 19.71 | -5.458 | 1.528 |
| bf0_0124563_8_0 | 962.13 | 57.60 | 4.86 | -5.606 | 0.376 |
| bf10_0124563_8_0 | 956.27 | 57.24 | 4.62 | -5.835 | 0.630 |
| bf1_0124563_8_0 | 955.22 | 57.18 | 7.65 | -6.171 | 0.554 |
| bf12_0124563_8_0 | 948.52 | 56.78 | 13.92 | -6.188 | 1.074 |
| bf3_0124563_8_0 | 953.20 | 57.06 | 5.33 | -6.331 | 0.274 |
| bf5_0124563_8_0 | 953.90 | 57.10 | 4.75 | -6.361 | 0.412 |
| bf4_0124563_8_0 | 949.51 | 56.84 | 9.65 | -6.510 | 0.579 |
| bf16_0124563_8_0 | 947.50 | 56.72 | 7.24 | -6.750 | 0.320 |
| bf11_0124563_8_0 | 946.88 | 56.68 | 6.02 | -6.783 | 0.343 |
| bf14_0124563_8_0 | 946.60 | 56.67 | 4.62 | -7.227 | 0.431 |
| bf15_0124563_8_0 | 941.54 | 56.36 | 3.09 | -7.476 | 0.301 |

### Repeat on longer groups of launches

`DIRECT=1 RAND=37048 timeout -k3 103 /workspace/scope/rd23 58 12 0 pairfour_0124563_8_0 vj4_0124563_8_0 be22_0124563_8_0 bf0_0124563_8_0 bf9_0124563_8_0`

281 samples, 990.0 MHz, 308.96 W, 57 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| vj4_0124563_8_0 | 1029.47 | 61.63 | 1.04 | +0.035 | 0.096 |
| pairfour_0124563_8_0 | 1028.66 | 61.58 | 0.53 | +0.000 | 0.000 |
| bf9_0124563_8_0 | 1009.61 | 60.44 | 0.45 | -1.837 | 0.034 |
| be22_0124563_8_0 | 951.22 | 56.94 | 0.57 | -7.513 | 0.033 |
| bf0_0124563_8_0 | 943.77 | 56.50 | 0.62 | -8.209 | 0.052 |

**Revert the switched design.** Increasing the
number of iterations between changes improved
performance, with the best rate at 128 iterations,
equivalent to keeping the two layers sequential.
Even this design lost 1.837% in the longer test
with SE 0.034 percentage points. The phase length
of four cost 8.209%. The earlier hybrid vj4 showed
+0.035%, SE 0.096 in this test and +0.015%, SE
0.353 in [equalpair.md](equalpair.md). No clear
gain over the worker's two independent grids.
The clocks on the short runs can favor the
worker adjacent to one with a different power
profile. The longer runs had a smaller spread
for all five workers than in the corresponding
short tests.

