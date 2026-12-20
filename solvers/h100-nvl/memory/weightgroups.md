# Assigning the paired weight columns

## Hypothesis before measurements, 2026-12-18

The sweep of four-row assignments in [panels.md](panels.md)
permutes the physical groups while preserving increasing
order within each activation-sharing set. This leaves some
assignments of weights untested. The weight panels with
the same columns belong to the pairs 0/4, 1/5, 2/6 and
3/7. Group 7 is the smaller launches. The selected
grouping currently separates the two readers of every
weight. Assign two whole pairs to each group of clusters
found by the weight scan instead. Keep group 7 fixed.
Three different choices allow this. This splits activation
sharing, but if the potential reduction in replicated
weight storage pays off we could recover 0.3 to 0.7%
of the last three products. Compare aligned and rotated
K starts. Include controls with one swapped cluster.

Use exactly the current kernels and change the layout
input only. All placements must be bijections. Check
coverage, transfer sizes, peer identities, retained slots
and output addresses, then compare the entire outputs
on the device.

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 placement21.cpp -o check21 && ./check21`

The host model checked all 35 possible results of
the existing scan, 26 orders with phase choices for
each, and both forms of the final product. All 1,820
cases passed, covering 30,750,720 tiles, 492,011,520
stages and 197,550,080 peer checks.

## Results

Hardware, initial worker and choice of 0124563 as
control order in [handoff.md](handoff.md). Here sx0
uses the unchanged last three products in isolation.
The middle number in each suffix gives the K rotation
in 256-wide steps of the upper group relative to
the lower. The last number rotates successive column
groups. The first seven digits give physical to logical
group order. Tests with head zero cover the regular
product and those with head one the final two layers.
Clock and power samples are for the complete job
covering both sets. No CPU worker is active here.

```sh
VERIFY=1 RAND=8089 timeout -k2 30 /workspace/scope/rd9 1 8 0 sx0_0124563_8_0 sx0_0124563_0_0 sx0_0124563_4_0 sx0_0412635_8_0 sx0_0412635_0_0 sx0_0412635_4_0 sx0_0412635_0_4 sx0_0412635_8_4 sx0_0421536_8_0 sx0_0421536_0_0 sx0_0421536_4_0 sx0_0421536_0_4 sx0_0421536_8_4 sx0_1520436_8_0 sx0_1520436_0_0 sx0_1520436_4_0 sx0_1520436_0_4 sx0_1520436_8_4 sx0_0124536_8_0 sx0_0124536_0_0 sx0_0421563_8_0 sx0_0421563_0_0 sx0_0142365_8_0 sx0_0142365_0_0 sx0_0451236_8_0 sx0_0451236_0_0
VERIFY=1 RAND=80891 timeout -k2 30 /workspace/scope/rd9 1 8 1 sx0_0124563_8_0 sx0_0124563_0_0 sx0_0124563_4_0 sx0_0412635_8_0 sx0_0412635_0_0 sx0_0412635_4_0 sx0_0412635_0_4 sx0_0412635_8_4 sx0_0421536_8_0 sx0_0421536_0_0 sx0_0421536_4_0 sx0_0421536_0_4 sx0_0421536_8_4 sx0_1520436_8_0 sx0_1520436_0_0 sx0_1520436_4_0 sx0_1520436_0_4 sx0_1520436_8_4 sx0_0124536_8_0 sx0_0124536_0_0 sx0_0421563_8_0 sx0_0421563_0_0 sx0_0142365_8_0 sx0_0142365_0_0 sx0_0451236_8_0 sx0_0451236_0_0
```

All 26 choices agreed on the initial checksums
`d65addc6e6b479e4` and `3a238e13c04887a2`
respectively, and on every output byte for eight
fresh inputs each. The two comparisons cover
830,472,192 bytes and 25,952,256 bytes per input.

`RAND=94282 timeout -k3 63 /workspace/scope/rd9 18 12 0 sx0_0124563_8_0 sx0_0124563_0_0 sx0_0124563_4_0 sx0_0412635_8_0 sx0_0412635_0_0 sx0_0412635_4_0 sx0_0412635_0_4 sx0_0412635_8_4 sx0_0421536_8_0 sx0_0421536_0_0 sx0_0421536_4_0 sx0_0421536_0_4 sx0_0421536_8_4 sx0_1520436_8_0 sx0_1520436_0_0 sx0_1520436_4_0 sx0_1520436_0_4 sx0_1520436_8_4 sx0_0124536_8_0 sx0_0124536_0_0 sx0_0421563_8_0 sx0_0421563_0_0 sx0_0142365_8_0 sx0_0142365_0_0 sx0_0451236_8_0 sx0_0451236_0_0`

462 sensor samples for the job, median 945.0 MHz, median 308.81 W, maximum 70.0 °C, mask 0x5. Checksum `3c667330b0e69600`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 974.41 | 58.33 | 4.45 | +0.000 | 0.000 |
| 1 | sx0_0124563_0_0 | 974.82 | 58.35 | 5.39 | -0.405 | 0.563 |
| 1 | sx0_0124563_4_0 | 975.86 | 58.42 | 3.04 | -0.437 | 0.466 |
| 1 | sx0_0412635_8_0 | 974.34 | 58.33 | 2.64 | -0.113 | 0.572 |
| 1 | sx0_0412635_0_0 | 976.59 | 58.46 | 3.28 | +0.157 | 0.335 |
| 1 | sx0_0412635_4_0 | 976.54 | 58.46 | 4.72 | -0.353 | 0.415 |
| 1 | sx0_0412635_0_4 | 962.42 | 57.61 | 3.84 | -1.106 | 0.537 |
| 1 | sx0_0412635_8_4 | 962.04 | 57.59 | 3.14 | -1.480 | 0.264 |
| 1 | sx0_0421536_8_0 | 974.76 | 58.35 | 4.36 | -0.461 | 0.479 |
| 1 | sx0_0421536_0_0 | 967.48 | 57.92 | 4.01 | -0.655 | 0.238 |
| 1 | sx0_0421536_4_0 | 968.50 | 57.98 | 3.44 | -0.422 | 0.400 |
| 1 | sx0_0421536_0_4 | 962.88 | 57.64 | 3.82 | -0.921 | 0.202 |
| 1 | sx0_0421536_8_4 | 957.77 | 57.33 | 4.81 | -1.537 | 0.269 |
| 1 | sx0_1520436_8_0 | 971.07 | 58.13 | 2.95 | -0.400 | 0.259 |
| 1 | sx0_1520436_0_0 | 976.48 | 58.45 | 3.49 | +0.095 | 0.373 |
| 1 | sx0_1520436_4_0 | 975.80 | 58.41 | 2.42 | -0.334 | 0.311 |
| 1 | sx0_1520436_0_4 | 968.24 | 57.96 | 3.85 | -1.033 | 0.253 |
| 1 | sx0_1520436_8_4 | 961.43 | 57.55 | 3.45 | -1.082 | 0.360 |
| 1 | sx0_0124536_8_0 | 971.03 | 58.13 | 3.94 | -0.294 | 0.334 |
| 1 | sx0_0124536_0_0 | 965.49 | 57.80 | 3.15 | -0.702 | 0.201 |
| 1 | sx0_0421563_8_0 | 967.66 | 57.93 | 3.13 | -0.498 | 0.427 |
| 1 | sx0_0421563_0_0 | 965.76 | 57.81 | 3.96 | -0.686 | 0.481 |
| 1 | sx0_0142365_8_0 | 967.69 | 57.93 | 4.33 | -0.670 | 0.392 |
| 1 | sx0_0142365_0_0 | 973.98 | 58.30 | 4.01 | -0.389 | 0.484 |
| 1 | sx0_0451236_8_0 | 960.82 | 57.52 | 6.18 | -0.920 | 0.269 |
| 1 | sx0_0451236_0_0 | 968.60 | 57.98 | 4.14 | -0.185 | 0.421 |


`RAND=94282 timeout -k3 63 /workspace/scope/rd9 18 12 1 sx0_0124563_8_0 sx0_0124563_0_0 sx0_0124563_4_0 sx0_0412635_8_0 sx0_0412635_0_0 sx0_0412635_4_0 sx0_0412635_0_4 sx0_0412635_8_4 sx0_0421536_8_0 sx0_0421536_0_0 sx0_0421536_4_0 sx0_0421536_0_4 sx0_0421536_8_4 sx0_1520436_8_0 sx0_1520436_0_0 sx0_1520436_4_0 sx0_1520436_0_4 sx0_1520436_8_4 sx0_0124536_8_0 sx0_0124536_0_0 sx0_0421563_8_0 sx0_0421563_0_0 sx0_0142365_8_0 sx0_0142365_0_0 sx0_0451236_8_0 sx0_0451236_0_0`

462 sensor samples for the job, median 945.0 MHz, median 308.81 W, maximum 70.0 °C, mask 0x5. Checksum `75b225b79b5fe028`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 999.54 | 59.83 | 2.01 | +0.000 | 0.000 |
| 1 | sx0_0124563_0_0 | 1008.07 | 60.35 | 3.89 | +0.417 | 0.251 |
| 1 | sx0_0124563_4_0 | 1002.93 | 60.04 | 2.86 | +0.078 | 0.364 |
| 1 | sx0_0412635_8_0 | 999.78 | 59.85 | 2.47 | -0.142 | 0.418 |
| 1 | sx0_0412635_0_0 | 998.71 | 59.79 | 3.28 | -0.413 | 0.093 |
| 1 | sx0_0412635_4_0 | 1004.47 | 60.13 | 2.63 | +0.262 | 0.324 |
| 1 | sx0_0412635_0_4 | 970.93 | 58.12 | 3.88 | -3.209 | 0.204 |
| 1 | sx0_0412635_8_4 | 972.26 | 58.20 | 4.49 | -2.857 | 0.462 |
| 1 | sx0_0421536_8_0 | 997.61 | 59.72 | 2.29 | -0.152 | 0.268 |
| 1 | sx0_0421536_0_0 | 997.68 | 59.72 | 2.08 | -0.208 | 0.256 |
| 1 | sx0_0421536_4_0 | 998.90 | 59.80 | 2.74 | -0.130 | 0.372 |
| 1 | sx0_0421536_0_4 | 967.26 | 57.90 | 2.55 | -3.801 | 0.381 |
| 1 | sx0_0421536_8_4 | 963.31 | 57.67 | 4.43 | -3.740 | 0.296 |
| 1 | sx0_1520436_8_0 | 1000.14 | 59.87 | 3.59 | -0.173 | 0.266 |
| 1 | sx0_1520436_0_0 | 1008.02 | 60.34 | 1.60 | +0.319 | 0.251 |
| 1 | sx0_1520436_4_0 | 1003.78 | 60.09 | 4.64 | +0.289 | 0.359 |
| 1 | sx0_1520436_0_4 | 973.60 | 58.28 | 2.04 | -2.956 | 0.331 |
| 1 | sx0_1520436_8_4 | 966.69 | 57.87 | 2.91 | -3.618 | 0.282 |
| 1 | sx0_0124536_8_0 | 1002.12 | 59.99 | 2.32 | +0.159 | 0.262 |
| 1 | sx0_0124536_0_0 | 1000.42 | 59.89 | 3.10 | -0.322 | 0.374 |
| 1 | sx0_0421563_8_0 | 1007.17 | 60.29 | 4.25 | +0.363 | 0.515 |
| 1 | sx0_0421563_0_0 | 1001.10 | 59.93 | 5.55 | -0.019 | 0.550 |
| 1 | sx0_0142365_8_0 | 1003.63 | 60.08 | 2.94 | +0.040 | 0.277 |
| 1 | sx0_0142365_0_0 | 998.86 | 59.79 | 3.25 | -0.292 | 0.591 |
| 1 | sx0_0451236_8_0 | 1002.44 | 60.01 | 2.21 | +0.023 | 0.328 |
| 1 | sx0_0451236_0_0 | 1000.42 | 59.89 | 2.79 | +0.019 | 0.360 |

The regular product showed no change above half a
standard error in the positive direction. The final
product showed two positive results near 0.4% on
aligned phases. Repeat with the control, that same
order with aligned phases, and the most promising
order with weight pairs grouped and aligned phases.

`RAND=57281 timeout -k3 40 /workspace/scope/rd9 40 28 1 sx0_0124563_8_0 sx0_0124563_0_0 sx0_1520436_0_0`

125 sensor samples for the job, median 990.0 MHz, median 308.51 W, maximum 71.0 °C, mask 0x4. Checksum `ebf7597254fda788`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1009.98 | 60.46 | 7.15 | +0.000 | 0.000 |
| 1 | sx0_0124563_0_0 | 1005.35 | 60.18 | 5.78 | -0.783 | 0.306 |
| 1 | sx0_1520436_0_0 | 1000.69 | 59.90 | 7.61 | -0.876 | 0.329 |


Reverted. Both comparisons reversed sign in a longer
test. Clock variation was substantial. There is no
support in these measurements for switching to
weight-based grouping or aligning the K starts.

