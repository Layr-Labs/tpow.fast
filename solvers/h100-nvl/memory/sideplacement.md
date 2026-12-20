# Placement of the two one-way handoffs

## Before measurement, 2026-12-19 UTC

The transfer-only weight test in [bundles.md](bundles.md) identifies 4
main groups that should be assigned to the first of two simultaneous
matrices. The new [opening](sideopening.md) and
[projection](sideprojection.md) schedules replace some of the weight
traffic with activations and two overlapping sets of publications. In the
opening one of the late groups is the concurrent embedding. Test the same
35 placements as in their correctness checks at sustained rates. The goal
is to detect a missed assignment that is at least 0.5% ahead of the
proxy's choice on the pair, which could justify a more representative
selection kernel. If the weight test still gives a clear winner, reuse it
unchanged.

Keep the exact two handoff kernels for this experiment, without changing
their bias, weight or input layouts or the choice of initial K panel. Use
a short comparison to rank candidates. An apparent alternative in this
comparison requires independent confirmation and an explanation of how to
select it across different devices. A fixed per-host layout in the worker
is unsuitable.

## Measurements

NVIDIA H100 NVL, default 310 W, driver 595.112.13, AMD EPYC 9654,
2026-12-19 UTC. Same unchanged control as [the combined
test](tworeleases.md). CUDA 12.8.93, exact sf87h and rf85a binaries as
checked in [the opening](independentcluster.md) and [the
projection](independentprojection.md). The selector used 0412356 for both.
Timing excludes model preparation and digest. No CPU samples. Peak is the
nominal 1670.5 TOPS. Each change uses the ratio of sums of paired trials
against that choice. SE in percentage points.

```
timeout -k3 62 /workspace/scope/weights8 10 6 897537 1 48 > data
48 110.0 0412356 14.38 4051623 17.14 10 10
```

## Additional hypothesis before the single-weight tests

The target layout in the opening pair looked well ahead of the others
after three pairs. On the other hand, the relative rate of the two
independent products compared to the same layout on the paired products
has changed by over a percentage point since the previous allocation. The
independent products on the previous board used 0124563. They might each
separately prefer an order other than 0412356. Compare the same 35
placements on fepr0 and prhead0 to test this. The combined placement that
minimizes the time to read two sets of weights need not suit a single set.
An advantage of at least 0.5% for either independent pair over 0412356
could influence which of the combined workers to try further.

## Opening with the extra reader

`DIRECT=1 RAND=917241 timeout -k3 83 /workspace/scope/rd55 9 8 0 sf87h_0412356_8_0 sf87h_0123456_8_0 sf87h_4560123_8_0 sf87h_4506123_8_0 sf87h_4056123_8_0 sf87h_0456123_8_0 sf87h_4501623_8_0 sf87h_4051623_8_0 sf87h_0451623_8_0 sf87h_4015623_8_0 sf87h_0415623_8_0 sf87h_0145623_8_0 sf87h_4501263_8_0 sf87h_4051263_8_0 sf87h_0451263_8_0 sf87h_4015263_8_0 sf87h_0415263_8_0 sf87h_0145263_8_0 sf87h_4012563_8_0 sf87h_0412563_8_0 sf87h_0142563_8_0 sf87h_0124563_8_0 sf87h_4501236_8_0 sf87h_4051236_8_0 sf87h_0451236_8_0 sf87h_4015236_8_0 sf87h_0415236_8_0 sf87h_0145236_8_0 sf87h_4012536_8_0 sf87h_0412536_8_0 sf87h_0142536_8_0 sf87h_0124536_8_0 sf87h_4012356_8_0 sf87h_0142356_8_0 sf87h_0124356_8_0`

226 samples, 1020.0 MHz, 308.19 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sf87h_0412356_8_0 | 1015.41 | 60.78 | 1.92 | +0.000 | 0.000 |
| sf87h_4501263_8_0 | 1006.15 | 60.23 | 1.90 | -1.103 | 0.417 |
| sf87h_0124356_8_0 | 1005.08 | 60.17 | 2.76 | -1.119 | 0.417 |
| sf87h_0123456_8_0 | 1001.24 | 59.94 | 2.97 | -1.238 | 0.344 |
| sf87h_4012356_8_0 | 1000.93 | 59.92 | 2.35 | -1.294 | 0.425 |
| sf87h_4501236_8_0 | 1001.66 | 59.96 | 1.88 | -1.449 | 0.329 |
| sf87h_0142356_8_0 | 999.28 | 59.82 | 2.87 | -1.582 | 0.409 |
| sf87h_0451236_8_0 | 998.13 | 59.75 | 3.63 | -1.753 | 0.764 |
| sf87h_0412563_8_0 | 993.16 | 59.45 | 2.18 | -2.021 | 0.603 |
| sf87h_0415263_8_0 | 991.48 | 59.35 | 1.86 | -2.421 | 0.155 |
| sf87h_0412536_8_0 | 992.11 | 59.39 | 2.27 | -2.439 | 0.249 |
| sf87h_4506123_8_0 | 986.19 | 59.04 | 2.87 | -2.481 | 0.411 |
| sf87h_0451263_8_0 | 988.73 | 59.19 | 1.79 | -2.679 | 0.312 |
| sf87h_4560123_8_0 | 987.77 | 59.13 | 2.03 | -2.757 | 0.266 |
| sf87h_4501623_8_0 | 986.55 | 59.06 | 1.49 | -2.839 | 0.382 |
| sf87h_0415236_8_0 | 984.05 | 58.91 | 1.84 | -3.010 | 0.304 |
| sf87h_0456123_8_0 | 981.10 | 58.73 | 4.39 | -3.455 | 0.706 |
| sf87h_0451623_8_0 | 979.89 | 58.66 | 1.75 | -3.598 | 0.312 |
| sf87h_4015623_8_0 | 975.47 | 58.39 | 1.92 | -3.666 | 0.490 |
| sf87h_0145236_8_0 | 975.48 | 58.39 | 2.47 | -3.865 | 0.451 |
| sf87h_0415623_8_0 | 975.29 | 58.38 | 2.11 | -3.927 | 0.170 |
| sf87h_4056123_8_0 | 980.50 | 58.70 | 2.54 | -3.959 | 0.335 |
| sf87h_4015263_8_0 | 974.95 | 58.36 | 1.58 | -3.966 | 0.234 |
| sf87h_0124536_8_0 | 974.65 | 58.34 | 1.72 | -3.997 | 0.437 |
| sf87h_0145623_8_0 | 975.66 | 58.41 | 2.90 | -4.079 | 0.244 |
| sf87h_4051263_8_0 | 970.31 | 58.08 | 2.33 | -4.211 | 0.317 |
| sf87h_4012563_8_0 | 970.32 | 58.09 | 1.96 | -4.233 | 0.128 |
| sf87h_4051623_8_0 | 971.41 | 58.15 | 2.14 | -4.236 | 0.392 |
| sf87h_4015236_8_0 | 968.39 | 57.97 | 2.63 | -4.369 | 0.347 |
| sf87h_0142563_8_0 | 969.00 | 58.01 | 3.18 | -4.371 | 0.649 |
| sf87h_4012536_8_0 | 969.38 | 58.03 | 2.95 | -4.379 | 0.252 |
| sf87h_4051236_8_0 | 965.74 | 57.81 | 2.59 | -4.722 | 0.369 |
| sf87h_0142536_8_0 | 967.27 | 57.90 | 1.97 | -4.797 | 0.348 |
| sf87h_0124563_8_0 | 966.71 | 57.87 | 1.93 | -4.820 | 0.228 |
| sf87h_0145263_8_0 | 964.82 | 57.76 | 1.89 | -4.859 | 0.184 |

## Last pair with the extra reader

`RAND=917242 timeout -k3 83 /workspace/scope/rd54 9 8 1 rf85a_0412356_8_0 rf85a_0123456_8_0 rf85a_4560123_8_0 rf85a_4506123_8_0 rf85a_4056123_8_0 rf85a_0456123_8_0 rf85a_4501623_8_0 rf85a_4051623_8_0 rf85a_0451623_8_0 rf85a_4015623_8_0 rf85a_0415623_8_0 rf85a_0145623_8_0 rf85a_4501263_8_0 rf85a_4051263_8_0 rf85a_0451263_8_0 rf85a_4015263_8_0 rf85a_0415263_8_0 rf85a_0145263_8_0 rf85a_4012563_8_0 rf85a_0412563_8_0 rf85a_0142563_8_0 rf85a_0124563_8_0 rf85a_4501236_8_0 rf85a_4051236_8_0 rf85a_0451236_8_0 rf85a_4015236_8_0 rf85a_0415236_8_0 rf85a_0145236_8_0 rf85a_4012536_8_0 rf85a_0412536_8_0 rf85a_0142536_8_0 rf85a_0124536_8_0 rf85a_4012356_8_0 rf85a_0142356_8_0 rf85a_0124356_8_0`

208 samples, 1095.0 MHz, 307.70 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| rf85a_0124356_8_0 | 1069.97 | 64.05 | 1.80 | +0.280 | 0.199 |
| rf85a_4501236_8_0 | 1070.18 | 64.06 | 2.66 | +0.246 | 0.320 |
| rf85a_0415263_8_0 | 1067.24 | 63.89 | 2.64 | +0.142 | 0.167 |
| rf85a_4012356_8_0 | 1066.94 | 63.87 | 1.77 | +0.119 | 0.038 |
| rf85a_0123456_8_0 | 1063.59 | 63.67 | 1.67 | +0.022 | 0.189 |
| rf85a_0412356_8_0 | 1064.96 | 63.75 | 2.28 | +0.000 | 0.000 |
| rf85a_0451236_8_0 | 1066.62 | 63.85 | 2.73 | -0.003 | 0.337 |
| rf85a_0412536_8_0 | 1065.75 | 63.80 | 2.72 | -0.096 | 0.281 |
| rf85a_4015263_8_0 | 1063.67 | 63.67 | 2.66 | -0.146 | 0.243 |
| rf85a_0142356_8_0 | 1063.72 | 63.68 | 2.62 | -0.152 | 0.355 |
| rf85a_0142563_8_0 | 1060.25 | 63.47 | 2.48 | -0.170 | 0.042 |
| rf85a_0415236_8_0 | 1060.86 | 63.51 | 2.76 | -0.236 | 0.504 |
| rf85a_4501263_8_0 | 1059.56 | 63.43 | 2.69 | -0.271 | 0.332 |
| rf85a_0412563_8_0 | 1062.49 | 63.60 | 2.82 | -0.348 | 0.284 |
| rf85a_0142536_8_0 | 1060.66 | 63.49 | 2.76 | -0.364 | 0.371 |
| rf85a_0124563_8_0 | 1058.52 | 63.37 | 2.63 | -0.367 | 0.148 |
| rf85a_4012563_8_0 | 1063.88 | 63.69 | 2.68 | -0.381 | 0.673 |
| rf85a_4012536_8_0 | 1063.08 | 63.64 | 2.73 | -0.383 | 0.523 |
| rf85a_0451263_8_0 | 1064.43 | 63.72 | 2.90 | -0.386 | 0.327 |
| rf85a_0145236_8_0 | 1058.64 | 63.37 | 2.99 | -0.461 | 0.372 |
| rf85a_4051236_8_0 | 1060.16 | 63.46 | 2.80 | -0.476 | 0.152 |
| rf85a_4560123_8_0 | 1056.38 | 63.24 | 2.44 | -0.710 | 0.148 |
| rf85a_0145263_8_0 | 1056.64 | 63.25 | 2.70 | -0.739 | 0.288 |
| rf85a_0124536_8_0 | 1056.33 | 63.23 | 1.87 | -0.818 | 0.215 |
| rf85a_4051263_8_0 | 1056.19 | 63.23 | 2.65 | -0.848 | 0.374 |
| rf85a_4015236_8_0 | 1054.72 | 63.14 | 2.52 | -0.908 | 0.398 |
| rf85a_4506123_8_0 | 1050.55 | 62.89 | 1.78 | -1.031 | 0.399 |
| rf85a_4501623_8_0 | 1053.14 | 63.04 | 1.83 | -1.039 | 0.179 |
| rf85a_4051623_8_0 | 1052.32 | 62.99 | 1.42 | -1.137 | 0.177 |
| rf85a_0456123_8_0 | 1051.24 | 62.93 | 1.57 | -1.148 | 0.158 |
| rf85a_0451623_8_0 | 1051.47 | 62.94 | 1.42 | -1.155 | 0.324 |
| rf85a_0145623_8_0 | 1053.72 | 63.08 | 1.41 | -1.197 | 0.091 |
| rf85a_0415623_8_0 | 1051.17 | 62.93 | 1.12 | -1.226 | 0.149 |
| rf85a_4056123_8_0 | 1048.97 | 62.79 | 2.10 | -1.637 | 0.255 |
| rf85a_4015623_8_0 | 1044.98 | 62.55 | 1.50 | -1.680 | 0.208 |

## Independent opening

`DIRECT=1 RAND=917827 timeout -k3 57 /workspace/scope/rd55 7 6 0 fepr0_0412356_8_0 fepr0_0123456_8_0 fepr0_4560123_8_0 fepr0_4506123_8_0 fepr0_4056123_8_0 fepr0_0456123_8_0 fepr0_4501623_8_0 fepr0_4051623_8_0 fepr0_0451623_8_0 fepr0_4015623_8_0 fepr0_0415623_8_0 fepr0_0145623_8_0 fepr0_4501263_8_0 fepr0_4051263_8_0 fepr0_0451263_8_0 fepr0_4015263_8_0 fepr0_0415263_8_0 fepr0_0145263_8_0 fepr0_4012563_8_0 fepr0_0412563_8_0 fepr0_0142563_8_0 fepr0_0124563_8_0 fepr0_4501236_8_0 fepr0_4051236_8_0 fepr0_0451236_8_0 fepr0_4015236_8_0 fepr0_0415236_8_0 fepr0_0145236_8_0 fepr0_4012536_8_0 fepr0_0412536_8_0 fepr0_0142536_8_0 fepr0_0124536_8_0 fepr0_4012356_8_0 fepr0_0142356_8_0 fepr0_0124356_8_0`

138 samples, 1050.0 MHz, 308.22 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_0124563_8_0 | 1026.53 | 61.45 | 1.05 | +0.400 | 0.087 |
| fepr0_0145263_8_0 | 1026.51 | 61.45 | 1.59 | +0.330 | 0.328 |
| fepr0_4051623_8_0 | 1026.45 | 61.45 | 1.67 | +0.258 | 0.281 |
| fepr0_4501263_8_0 | 1027.82 | 61.53 | 1.82 | +0.243 | 0.371 |
| fepr0_4015236_8_0 | 1024.72 | 61.34 | 1.66 | +0.125 | 0.315 |
| fepr0_4015623_8_0 | 1024.22 | 61.31 | 2.10 | +0.084 | 0.235 |
| fepr0_4501236_8_0 | 1022.05 | 61.18 | 1.49 | +0.008 | 0.405 |
| fepr0_0451623_8_0 | 1025.50 | 61.39 | 2.44 | +0.007 | 0.384 |
| fepr0_4012536_8_0 | 1019.96 | 61.06 | 1.42 | +0.001 | 0.081 |
| fepr0_0412356_8_0 | 1021.50 | 61.15 | 1.72 | +0.000 | 0.000 |
| fepr0_0145623_8_0 | 1021.92 | 61.17 | 2.16 | -0.012 | 0.556 |
| fepr0_0124536_8_0 | 1021.64 | 61.16 | 2.42 | -0.082 | 0.119 |
| fepr0_0145236_8_0 | 1018.16 | 60.95 | 1.55 | -0.105 | 0.177 |
| fepr0_0142563_8_0 | 1019.32 | 61.02 | 1.84 | -0.106 | 0.548 |
| fepr0_0415263_8_0 | 1019.45 | 61.03 | 1.84 | -0.130 | 0.384 |
| fepr0_0451236_8_0 | 1020.23 | 61.07 | 2.13 | -0.144 | 0.364 |
| fepr0_4506123_8_0 | 1025.86 | 61.41 | 2.92 | -0.157 | 0.175 |
| fepr0_4012356_8_0 | 1019.03 | 61.00 | 2.65 | -0.171 | 0.323 |
| fepr0_4560123_8_0 | 1020.24 | 61.07 | 2.64 | -0.273 | 0.278 |
| fepr0_0412563_8_0 | 1020.77 | 61.11 | 2.93 | -0.303 | 0.293 |
| fepr0_4012563_8_0 | 1022.18 | 61.19 | 2.71 | -0.312 | 0.289 |
| fepr0_4056123_8_0 | 1021.29 | 61.14 | 2.96 | -0.370 | 0.591 |
| fepr0_0142536_8_0 | 1020.22 | 61.07 | 3.00 | -0.401 | 0.167 |
| fepr0_4051236_8_0 | 1018.85 | 60.99 | 2.97 | -0.414 | 0.508 |
| fepr0_4501623_8_0 | 1017.31 | 60.90 | 2.29 | -0.428 | 0.248 |
| fepr0_4015263_8_0 | 1017.84 | 60.93 | 2.95 | -0.494 | 0.780 |
| fepr0_4051263_8_0 | 1017.57 | 60.91 | 2.30 | -0.512 | 0.480 |
| fepr0_0124356_8_0 | 1017.98 | 60.94 | 2.98 | -0.528 | 0.855 |
| fepr0_0142356_8_0 | 1014.19 | 60.71 | 2.97 | -0.530 | 0.230 |
| fepr0_0451263_8_0 | 1014.87 | 60.75 | 2.98 | -0.620 | 0.061 |
| fepr0_0123456_8_0 | 1013.32 | 60.66 | 3.02 | -0.663 | 0.757 |
| fepr0_0456123_8_0 | 1014.93 | 60.76 | 2.98 | -0.728 | 0.112 |
| fepr0_0415623_8_0 | 1006.72 | 60.26 | 2.99 | -0.967 | 0.749 |
| fepr0_0412536_8_0 | 1012.13 | 60.59 | 2.22 | -1.008 | 0.240 |
| fepr0_0415236_8_0 | 1002.28 | 60.00 | 3.03 | -1.140 | 0.510 |

## Independent last pair

`RAND=917828 timeout -k3 57 /workspace/scope/rd54 7 6 1 prhead0_0412356_8_0 prhead0_0123456_8_0 prhead0_4560123_8_0 prhead0_4506123_8_0 prhead0_4056123_8_0 prhead0_0456123_8_0 prhead0_4501623_8_0 prhead0_4051623_8_0 prhead0_0451623_8_0 prhead0_4015623_8_0 prhead0_0415623_8_0 prhead0_0145623_8_0 prhead0_4501263_8_0 prhead0_4051263_8_0 prhead0_0451263_8_0 prhead0_4015263_8_0 prhead0_0415263_8_0 prhead0_0145263_8_0 prhead0_4012563_8_0 prhead0_0412563_8_0 prhead0_0142563_8_0 prhead0_0124563_8_0 prhead0_4501236_8_0 prhead0_4051236_8_0 prhead0_0451236_8_0 prhead0_4015236_8_0 prhead0_0415236_8_0 prhead0_0145236_8_0 prhead0_4012536_8_0 prhead0_0412536_8_0 prhead0_0142536_8_0 prhead0_0124536_8_0 prhead0_4012356_8_0 prhead0_0142356_8_0 prhead0_0124356_8_0`

133 samples, 1050.0 MHz, 308.20 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0412356_8_0 | 1059.07 | 63.40 | 0.18 | +0.000 | 0.000 |
| prhead0_4056123_8_0 | 1058.52 | 63.37 | 0.75 | -0.149 | 0.136 |
| prhead0_0142563_8_0 | 1058.69 | 63.38 | 1.00 | -0.174 | 0.124 |
| prhead0_0415623_8_0 | 1058.66 | 63.37 | 0.97 | -0.176 | 0.187 |
| prhead0_4012356_8_0 | 1058.56 | 63.37 | 1.03 | -0.262 | 0.123 |
| prhead0_4051263_8_0 | 1058.55 | 63.37 | 1.25 | -0.266 | 0.193 |
| prhead0_0124356_8_0 | 1058.53 | 63.37 | 1.02 | -0.278 | 0.140 |
| prhead0_4051623_8_0 | 1057.48 | 63.30 | 0.96 | -0.307 | 0.191 |
| prhead0_4015236_8_0 | 1058.37 | 63.36 | 1.58 | -0.400 | 0.224 |
| prhead0_0123456_8_0 | 1058.85 | 63.39 | 1.44 | -0.409 | 0.216 |
| prhead0_0142356_8_0 | 1058.51 | 63.36 | 1.46 | -0.417 | 0.194 |
| prhead0_0412536_8_0 | 1058.90 | 63.39 | 1.59 | -0.454 | 0.231 |
| prhead0_4015623_8_0 | 1055.66 | 63.19 | 1.32 | -0.484 | 0.344 |
| prhead0_4501623_8_0 | 1057.46 | 63.30 | 1.62 | -0.486 | 0.176 |
| prhead0_4012563_8_0 | 1052.90 | 63.03 | 1.26 | -0.505 | 0.090 |
| prhead0_0415263_8_0 | 1055.43 | 63.18 | 1.51 | -0.547 | 0.292 |
| prhead0_0142536_8_0 | 1059.00 | 63.39 | 1.90 | -0.558 | 0.282 |
| prhead0_0124536_8_0 | 1058.70 | 63.38 | 2.99 | -0.573 | 0.469 |
| prhead0_4501263_8_0 | 1055.78 | 63.20 | 2.21 | -0.586 | 0.422 |
| prhead0_0124563_8_0 | 1055.46 | 63.18 | 2.32 | -0.607 | 0.335 |
| prhead0_4506123_8_0 | 1053.03 | 63.04 | 1.52 | -0.628 | 0.050 |
| prhead0_0415236_8_0 | 1054.49 | 63.12 | 1.70 | -0.649 | 0.335 |
| prhead0_0451263_8_0 | 1052.50 | 63.01 | 1.69 | -0.714 | 0.363 |
| prhead0_0145263_8_0 | 1052.50 | 63.01 | 1.84 | -0.744 | 0.371 |
| prhead0_4501236_8_0 | 1055.37 | 63.18 | 2.02 | -0.746 | 0.197 |
| prhead0_0451623_8_0 | 1055.15 | 63.16 | 2.30 | -0.776 | 0.268 |
| prhead0_0456123_8_0 | 1046.27 | 62.63 | 1.38 | -0.872 | 0.265 |
| prhead0_0145236_8_0 | 1048.95 | 62.79 | 1.79 | -0.896 | 0.064 |
| prhead0_0412563_8_0 | 1051.66 | 62.95 | 2.42 | -0.911 | 0.181 |
| prhead0_4051236_8_0 | 1050.93 | 62.91 | 2.15 | -0.913 | 0.107 |
| prhead0_4015263_8_0 | 1049.24 | 62.81 | 2.63 | -0.951 | 0.221 |
| prhead0_0451236_8_0 | 1050.03 | 62.86 | 2.64 | -1.028 | 0.131 |
| prhead0_0145623_8_0 | 1048.24 | 62.75 | 2.26 | -1.036 | 0.615 |
| prhead0_4560123_8_0 | 1050.75 | 62.90 | 2.99 | -1.045 | 0.237 |
| prhead0_4012536_8_0 | 1045.60 | 62.59 | 1.84 | -1.168 | 0.338 |

## Comparing the choices between two boards

The highest mean on the independent opening used the same placement as the
selected one on the previous board. Check that specific choice against the
present selected one on both independent kernels, with the paired kernel
as an additional control. This tests whether the difference is large
enough to consider different placements within one worker. Include another
contender if the independent final product illustrates a larger change.

### First two layers

`DIRECT=1 RAND=917424 timeout -k3 33 /workspace/scope/rd55 16 16 0 fepr0_0412356_8_0 fepr0_0124563_8_0 sf87h_0412356_8_0`

62 samples, 1065.0 MHz, 307.92 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sf87h_0412356_8_0 | 1033.58 | 61.87 | 3.91 | +1.727 | 0.883 |
| fepr0_0124563_8_0 | 1026.05 | 61.42 | 7.20 | +0.867 | 0.822 |
| fepr0_0412356_8_0 | 1019.43 | 61.03 | 5.77 | +0.000 | 0.000 |

### Last two layers

`RAND=917425 timeout -k3 33 /workspace/scope/rd54 16 16 1 prhead0_0412356_8_0 prhead0_0124563_8_0 rf85a_0412356_8_0`

59 samples, 1065.0 MHz, 307.61 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| rf85a_0412356_8_0 | 1064.93 | 63.75 | 2.30 | +0.179 | 0.309 |
| prhead0_0412356_8_0 | 1062.03 | 63.58 | 3.10 | +0.000 | 0.000 |
| prhead0_0124563_8_0 | 1058.06 | 63.34 | 4.72 | -0.568 | 0.337 |

The weight proxy selected the fastest of the 35 placements on the opening
with the extra reader, by 1.103% over second place. On the last pair
0124356 gained 0.280%, SE 0.199, and no layout showed a gain of 0.5%. The
independent last pair also came first on 0412356. On the independent
opening the previous board's 0124563 beat it by 0.400%, SE 0.087, followed
by 0.867%, SE 0.822. The second test had unusually high spread and the
same change was negative on the last pair. Keep the existing selector. In
particular there is no evidence for a new fixed placement or a second
choice for the independent products on the basis of these tests.
