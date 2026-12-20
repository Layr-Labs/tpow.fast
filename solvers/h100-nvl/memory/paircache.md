# L2 reservation with paired layers, 2026-12-19 UTC

## Hypothesis before editing the test driver

The [earlier reservation tests](frontier.md) found no advantage
from larger L2 reservations for one product at a time. In the
intervening changes, two 16 MiB weight matrices are now active
at once and the main clusters are not all accessing both. They
already request high retention. In the same window the opening
generates panels and writes the next activation while the
projection reads and replaces its own intermediate ring.
The live weights now require more than the default 11.25 MiB
reservation on the development NVL. At high clocks, if the
paired products displace weights, a larger reservation could
reduce the additional 500 to 1,000 cycles per tile seen in the
[profile](fastclock.md) by at least 200 cycles. Target 0.4% on
one or both products or a repeated energy benefit on the NVL.
Reserving too much space could evict the recently written
intermediates and slow down the handoff.

Change the context setting only in a standalone development
process. Do not change any kernel. Compare matched rates while
varying the L2 reservation on the two original pairs and the
22-column projection worker. Check both the requested and
effective size and require an identical complete output after
each change. Keep the existing default in the worker unless a
repeat identifies a benefit.

## Method

Build the two development drivers with CUDA 12.8.93, C++17,
-O3, sm_90a, line information and the shared CUDA runtime.
No changes to the previously checked CUDA modules. Select a
reservation outside the timed interval, after the last GPU
work completes. Use cudaDeviceGetLimit to record the initial
size, then cudaDeviceSetLimit and cudaDeviceGetLimit with
cudaLimitPersistingL2CacheSize. Clamp the requested byte count
to the supported maximum. R99 requests the initial number of
bytes. R0 and the other suffixes request that many MiB.
After setting a reservation, run one untimed grid for that
variant before recording the start event. Restore the initial
size at the end of timing. Compare complete outputs before
timing using new inputs for every round. Use captured graphs
for projection and direct launches for the opening.

## First test device

The 700 W H100 80GB in the [batching study](layerbatches.md)
has 50 MiB L2. The 48-step weight placement test chose
0124563 on all ten rounds.

```
timeout -k3 62 /workspace/scope/weights8 10 6 1167537 1 48
VERIFY=1 DIRECT=1 RAND=1169251 timeout -k2 65 /workspace/scope/rd116f 1 3 0 $opening
VERIFY=1 RAND=1169251 timeout -k2 65 /workspace/scope/rd116p 1 3 1 $projection
```

Append `_0124563_8_0_R` and the suffix number to each module
in succession. Use sc94i for the opening and sc95a, mp111p
and mp111a for projection. Each suffix passed the initial
comparison and all three randomized checks, with 830,472,192
bytes per opening and 25,952,256 per projection.

| Suffix | Effective reservation in MiB |
|---|---:|
| 99 | 9.375 |
| 0 | 0 |
| 4 | 6.25 |
| 8 | 9.375 |
| 12 | 12.5 |
| 16 | 18.75 |
| 20 | 21.875 |
| 24 | 25 |
| 28 | 28.125 |
| 32, 36, 40 | 31.25 |

Retain 8 as an equal-size control and drop 36 and 40 from
the timings.

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1979 TOPS.

`DIRECT=1 RAND=1169251 timeout -k3 101 /workspace/scope/rd116f 18 20 0 sc94i_0124563_8_0_R99 sc94i_0124563_8_0_R0 sc94i_0124563_8_0_R4 sc94i_0124563_8_0_R8 sc94i_0124563_8_0_R12 sc94i_0124563_8_0_R16 sc94i_0124563_8_0_R20 sc94i_0124563_8_0_R24 sc94i_0124563_8_0_R28 sc94i_0124563_8_0_R32`

185 samples, 1575.0 MHz, 697.99 W, 61 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc94i_0124563_8_0_R16 | 1587.55 | 80.22 | 4.84 | +0.237 | 0.381 |
| sc94i_0124563_8_0_R12 | 1592.64 | 80.48 | 4.73 | +0.221 | 0.248 |
| sc94i_0124563_8_0_R8 | 1594.30 | 80.56 | 4.33 | +0.064 | 0.180 |
| sc94i_0124563_8_0_R99 | 1590.78 | 80.38 | 3.79 | +0.000 | 0.000 |
| sc94i_0124563_8_0_R4 | 1589.71 | 80.33 | 4.34 | -0.132 | 0.234 |
| sc94i_0124563_8_0_R0 | 1591.48 | 80.42 | 5.22 | -0.252 | 0.285 |
| sc94i_0124563_8_0_R20 | 1579.86 | 79.83 | 4.93 | -0.957 | 0.134 |
| sc94i_0124563_8_0_R28 | 1565.11 | 79.09 | 4.21 | -1.359 | 0.340 |
| sc94i_0124563_8_0_R24 | 1567.51 | 79.21 | 3.48 | -1.688 | 0.246 |
| sc94i_0124563_8_0_R32 | 1556.74 | 78.66 | 3.00 | -1.999 | 0.314 |

## Graph comparisons with mp111p

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1164747 timeout -k3 101 /workspace/scope/rd116p 18 20 1 mp111p_0124563_8_0_R99 mp111p_0124563_8_0_R0 mp111p_0124563_8_0_R4 mp111p_0124563_8_0_R8 mp111p_0124563_8_0_R12 mp111p_0124563_8_0_R16 mp111p_0124563_8_0_R20 mp111p_0124563_8_0_R24 mp111p_0124563_8_0_R28 mp111p_0124563_8_0_R32`

176 samples, 1590.0 MHz, 698.67 W, 61 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| mp111p_0124563_8_0_R99 | 1657.39 | 83.75 | 4.47 | +0.000 | 0.000 |
| mp111p_0124563_8_0_R12 | 1641.02 | 82.92 | 4.76 | -0.746 | 0.241 |
| mp111p_0124563_8_0_R20 | 1645.76 | 83.16 | 5.44 | -0.846 | 0.306 |
| mp111p_0124563_8_0_R8 | 1651.52 | 83.45 | 5.10 | -0.855 | 0.584 |
| mp111p_0124563_8_0_R0 | 1650.53 | 83.40 | 5.09 | -0.865 | 0.381 |
| mp111p_0124563_8_0_R16 | 1645.10 | 83.13 | 6.07 | -0.890 | 0.384 |
| mp111p_0124563_8_0_R4 | 1646.73 | 83.21 | 5.34 | -1.238 | 0.628 |
| mp111p_0124563_8_0_R24 | 1640.85 | 82.91 | 7.43 | -1.312 | 0.585 |
| mp111p_0124563_8_0_R32 | 1636.73 | 82.70 | 5.31 | -1.616 | 0.385 |
| mp111p_0124563_8_0_R28 | 1633.12 | 82.52 | 5.19 | -1.948 | 0.486 |

## Graph comparisons with sc95a

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1166311 timeout -k3 101 /workspace/scope/rd116p 18 20 1 sc95a_0124563_8_0_R99 sc95a_0124563_8_0_R0 sc95a_0124563_8_0_R4 sc95a_0124563_8_0_R8 sc95a_0124563_8_0_R12 sc95a_0124563_8_0_R16 sc95a_0124563_8_0_R20 sc95a_0124563_8_0_R24 sc95a_0124563_8_0_R28 sc95a_0124563_8_0_R32`

179 samples, 1605.0 MHz, 699.28 W, 61 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc95a_0124563_8_0_R8 | 1625.38 | 82.13 | 4.36 | +0.195 | 0.179 |
| sc95a_0124563_8_0_R0 | 1626.76 | 82.20 | 2.87 | +0.188 | 0.393 |
| sc95a_0124563_8_0_R12 | 1626.56 | 82.19 | 4.54 | +0.129 | 0.220 |
| sc95a_0124563_8_0_R99 | 1626.01 | 82.16 | 5.18 | +0.000 | 0.000 |
| sc95a_0124563_8_0_R4 | 1624.88 | 82.11 | 3.36 | -0.046 | 0.391 |
| sc95a_0124563_8_0_R16 | 1626.55 | 82.19 | 5.20 | -0.088 | 0.269 |
| sc95a_0124563_8_0_R20 | 1624.36 | 82.08 | 5.19 | -0.289 | 0.593 |
| sc95a_0124563_8_0_R24 | 1621.69 | 81.94 | 3.87 | -0.584 | 0.283 |
| sc95a_0124563_8_0_R28 | 1619.17 | 81.82 | 5.01 | -0.813 | 0.591 |
| sc95a_0124563_8_0_R32 | 1616.21 | 81.67 | 4.40 | -1.090 | 0.519 |

## Decision

No setting yielded a reproducible gain. The two identical effective
sizes R99 and R8 differed by 0.064, −0.855 and 0.195 percent
respectively. The difference between the two measures for
mp111p is as large as the apparent loss for several real
changes. The earlier independent-grid study and the paired tests
here give no reason to override the default. Do not retain
the driver change in any worker.
