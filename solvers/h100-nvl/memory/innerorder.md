# Moving the embedding group within the selected set

## Hypothesis before measurement, 2026-12-18

The choice of groups in [mixed.md](mixed.md) selects
the upper three of seven physical clusters but keeps
the order within each set. In particular it always
puts the input producers on the last of those three
clusters. This does not distinguish which one of
them is supplying all the producers. Test the six
permutations of these and six ways of assigning
the four lower groups to columns for each one.
Only the runtime layout changes. The worker's
schedule and selected four plus three partition
are unchanged. With all six groups waiting on the
outputs of a seventh, differences in latency might
amount to 0.3 to 0.6% on the first product. Compare
against ua0 in the original order. Check every
addressing invariant, output byte and directed
dependency before comparing rates.

### Coverage and device comparison

```sh
g++ -std=c++17 -DQUAD=1 -O3 -Wall -Wextra -Itg12 check26.cpp -o check26 && ./check26
g++ -std=c++17 -O3 -Wall -Wextra -Itg12 dag26.cpp -o dag26 && ./dag26
VERIFY=1 RAND=34531 timeout -k2 36 /workspace/scope/rd11 1 4 0 ua0_0124563_8_0 ua0_3214560_8_0 ua0_0214563_8_0 ua0_1304562_8_0 ua0_1034562_8_0 ua0_2304561_8_0 ua0_0124653_8_0 ua0_3214650_8_0 ua0_0214653_8_0 ua0_1304652_8_0 ua0_1034652_8_0 ua0_2304651_8_0 ua0_0125463_8_0 ua0_3215460_8_0 ua0_0215463_8_0 ua0_1305462_8_0 ua0_1035462_8_0 ua0_2305461_8_0 ua0_0125643_8_0 ua0_3215640_8_0 ua0_0215643_8_0 ua0_1305642_8_0 ua0_1035642_8_0 ua0_2305641_8_0 ua0_0126453_8_0 ua0_3216450_8_0 ua0_0216453_8_0 ua0_1306452_8_0 ua0_1036452_8_0 ua0_2306451_8_0 ua0_0126543_8_0 ua0_3216540_8_0 ua0_0216543_8_0 ua0_1306542_8_0 ua0_1036542_8_0 ua0_2306541_8_0
```

With the selected upper set on the GPU from
[firstside.md](firstside.md), generate six
permutations of 4,5,6 and in each case put the
other groups in orders 0123, 3210, 0213, 1302,
1032 and 2301. The host checks from mixed.md
passed for 864 assignments including the changes
in phase. These covered 14,598,144 output tiles
and 233,570,304 stages. All 66,960 nodes were
reachable in topological order for the 36 dependency
graphs.

The first rental stopped before the logs of the
device check above or either of the following
memcheck tests could be collected. Those attempts
are inconclusive.

```sh
VERIFY=1 DIRECT=1 RAND=8786 timeout -k2 45 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd23 1 1 0 pairfour_0124563_8_0 pairtwo_0124563_8_0 vk0_0124563_8_0 vk1_0124563_8_0 vk2_0124563_8_0 vk3_0124563_8_0 vk4_0124563_8_0 vj1_0124563_8_0 vj3_0124563_8_0 vj4_0124563_8_0
VERIFY=1 RAND=8745 timeout -k2 45 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 1 0 ua0_0124563_8_0 vn0_0124563_8_0 vn1_0124563_8_0 vn2_0124563_8_0 vn5_0124563_8_0 vn6_0124563_8_0 vn7_0124563_8_0 vn12_0124563_8_0 vn15_0124563_8_0 uv0_0124563_8_0 uv6_0124563_8_0 uv9_0124563_8_0 uv12_0124563_8_0
```

### Hardware and fresh control

H100 NVL at the provider default of 310 W, AMD EPYC
9374F, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. These and the other tests in
the retry below ran on the same board. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. This CPU lacks AMX.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q26ctl | orig | 2 | 996.538 | 59.66 | 1.35 | 982.5 | 308.58 | 48 | 0x4 | 0.0089 | +0.000 | 0.000 |


Both control runs passed the comparison in mirror.py.
Run the group selection, rerun both memory checks
with a longer allowance on the first and include uv8
on the second. Repeat the device check above unchanged.

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 DIRECT=1 RAND=8786 timeout -k2 55 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd23 1 1 0 pairfour_0124563_8_0 pairtwo_0124563_8_0 vk0_0124563_8_0 vk1_0124563_8_0 vk2_0124563_8_0 vk3_0124563_8_0 vk4_0124563_8_0 vj1_0124563_8_0 vj3_0124563_8_0 vj4_0124563_8_0
VERIFY=1 RAND=8745 timeout -k2 45 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 1 0 ua0_0124563_8_0 vn0_0124563_8_0 vn1_0124563_8_0 vn2_0124563_8_0 vn5_0124563_8_0 vn6_0124563_8_0 vn7_0124563_8_0 vn12_0124563_8_0 vn15_0124563_8_0 uv0_0124563_8_0 uv6_0124563_8_0 uv9_0124563_8_0 uv12_0124563_8_0 uv8_0124563_8_0
```

0124563 won nine of ten passes, with a median of
110.4 microseconds and 4051236 second at +13.94%.
Compute Sanitizer reported zero errors for both tests.
All 10 two-product modules gave the same checksum
`736b334423871843` and all 14 first-product modules
gave `e0109fdfa0f1c6fa`. Every byte of the separate
fresh results matched within each test. For the 36
orders tried on the first product all checksums
were `b8606ad945ddeb33`, and the four fresh inputs
each gave 830,472,192 matching bytes per order.

### First product times

Use the measurement and statistics conventions in
[firstside.md](firstside.md). A single control binary
implements all layouts here, the runtime argument
selects the permutation.

`RAND=32466 timeout -k3 101 /workspace/scope/rd11 18 16 0 ua0_0124563_8_0 ua0_3214560_8_0 ua0_0214563_8_0 ua0_1304562_8_0 ua0_1034562_8_0 ua0_2304561_8_0 ua0_0124653_8_0 ua0_3214650_8_0 ua0_0214653_8_0 ua0_1304652_8_0 ua0_1034652_8_0 ua0_2304651_8_0 ua0_0125463_8_0 ua0_3215460_8_0 ua0_0215463_8_0 ua0_1305462_8_0 ua0_1035462_8_0 ua0_2305461_8_0 ua0_0125643_8_0 ua0_3215640_8_0 ua0_0215643_8_0 ua0_1305642_8_0 ua0_1035642_8_0 ua0_2305641_8_0 ua0_0126453_8_0 ua0_3216450_8_0 ua0_0216453_8_0 ua0_1306452_8_0 ua0_1036452_8_0 ua0_2306451_8_0 ua0_0126543_8_0 ua0_3216540_8_0 ua0_0216543_8_0 ua0_1306542_8_0 ua0_1036542_8_0 ua0_2306541_8_0`

428 sensor samples for the job, median 1005.0 MHz, median 308.455 W, maximum 60.0 °C, mask 0x5. Checksum `afe8f94903c3e7f4`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 950.87 | 56.92 | 4.13 | +0.000 | 0.000 |
| 1 | ua0_3214560_8_0 | 951.18 | 56.94 | 2.42 | +0.012 | 0.174 |
| 1 | ua0_0214563_8_0 | 950.67 | 56.91 | 2.24 | +0.331 | 0.246 |
| 1 | ua0_1304562_8_0 | 952.29 | 57.01 | 3.00 | +0.335 | 0.120 |
| 1 | ua0_1034562_8_0 | 951.67 | 56.97 | 3.50 | +0.041 | 0.177 |
| 1 | ua0_2304561_8_0 | 951.69 | 56.97 | 2.76 | +0.164 | 0.135 |
| 1 | ua0_0124653_8_0 | 951.72 | 56.97 | 2.78 | +0.089 | 0.238 |
| 1 | ua0_3214650_8_0 | 953.13 | 57.06 | 2.54 | +0.199 | 0.203 |
| 1 | ua0_0214653_8_0 | 951.26 | 56.94 | 3.89 | +0.117 | 0.165 |
| 1 | ua0_1304652_8_0 | 953.57 | 57.08 | 2.87 | -0.004 | 0.171 |
| 1 | ua0_1034652_8_0 | 950.54 | 56.90 | 2.50 | +0.027 | 0.152 |
| 1 | ua0_2304651_8_0 | 952.11 | 57.00 | 3.78 | -0.119 | 0.074 |
| 1 | ua0_0125463_8_0 | 950.65 | 56.91 | 3.74 | +0.041 | 0.229 |
| 1 | ua0_3215460_8_0 | 951.87 | 56.98 | 3.05 | +0.028 | 0.162 |
| 1 | ua0_0215463_8_0 | 950.03 | 56.87 | 3.14 | -0.347 | 0.155 |
| 1 | ua0_1305462_8_0 | 952.75 | 57.03 | 2.41 | +0.219 | 0.169 |
| 1 | ua0_1035462_8_0 | 950.65 | 56.91 | 3.10 | +0.042 | 0.321 |
| 1 | ua0_2305461_8_0 | 952.93 | 57.04 | 3.44 | +0.068 | 0.121 |
| 1 | ua0_0125643_8_0 | 950.39 | 56.89 | 2.54 | +0.080 | 0.301 |
| 1 | ua0_3215640_8_0 | 952.38 | 57.01 | 3.09 | -0.015 | 0.294 |
| 1 | ua0_0215643_8_0 | 954.97 | 57.17 | 4.09 | +0.220 | 0.241 |
| 1 | ua0_1305642_8_0 | 956.17 | 57.24 | 2.24 | +0.322 | 0.203 |
| 1 | ua0_1035642_8_0 | 950.20 | 56.88 | 3.40 | +0.032 | 0.250 |
| 1 | ua0_2305641_8_0 | 954.32 | 57.13 | 2.62 | +0.046 | 0.173 |
| 1 | ua0_0126453_8_0 | 951.69 | 56.97 | 3.11 | -0.015 | 0.199 |
| 1 | ua0_3216450_8_0 | 953.85 | 57.10 | 2.65 | +0.247 | 0.165 |
| 1 | ua0_0216453_8_0 | 953.93 | 57.10 | 3.12 | +0.152 | 0.174 |
| 1 | ua0_1306452_8_0 | 951.39 | 56.95 | 4.09 | +0.111 | 0.241 |
| 1 | ua0_1036452_8_0 | 950.64 | 56.91 | 3.14 | -0.158 | 0.203 |
| 1 | ua0_2306451_8_0 | 951.86 | 56.98 | 2.61 | -0.127 | 0.191 |
| 1 | ua0_0126543_8_0 | 951.04 | 56.93 | 3.11 | -0.066 | 0.228 |
| 1 | ua0_3216540_8_0 | 951.35 | 56.95 | 2.34 | -0.039 | 0.209 |
| 1 | ua0_0216543_8_0 | 950.71 | 56.91 | 3.11 | +0.014 | 0.237 |
| 1 | ua0_1306542_8_0 | 949.96 | 56.87 | 3.44 | +0.024 | 0.180 |
| 1 | ua0_1036542_8_0 | 952.28 | 57.01 | 3.11 | +0.110 | 0.203 |
| 1 | ua0_2306541_8_0 | 953.81 | 57.10 | 3.14 | +0.079 | 0.212 |

Group the data by the upper assignment. Take the
mean of the six pair sums with that assignment for
each pair of rounds. Use the same comparison against
the mean for 456. All five alternatives trailed it,
by 0.033 to 0.139%. Comparing only by position of
group 6, the mean for position 3 was -0.050% with
SE 0.043, and for position 4 it was +0.005% with
SE 0.055 against position 5. There is little
evidence that moving the producers helps.

Averaging instead by order of the four lower groups
gave +0.147%, SE 0.049, for 1302 against 0123.
Repeat the three largest individual results,
including two using 1302, with more repetitions
and fresh data.

`RAND=45496 timeout -k3 72 /workspace/scope/rd11 39 48 0 ua0_0124563_8_0 ua0_1304562_8_0 ua0_0214563_8_0 ua0_1305642_8_0`

283 sensor samples for the job, median 1020.0 MHz, median 308.42 W, maximum 62.0 °C, mask 0x4. Checksum `87a0d940f3931896`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 965.64 | 57.81 | 9.57 | +0.000 | 0.000 |
| 1 | ua0_1304562_8_0 | 965.51 | 57.80 | 4.15 | -0.004 | 0.081 |
| 1 | ua0_0214563_8_0 | 965.58 | 57.80 | 4.90 | -0.255 | 0.206 |
| 1 | ua0_1305642_8_0 | 965.28 | 57.78 | 7.93 | -0.162 | 0.162 |

Revert the alternatives. All three paired changes
were negative on the repeat. Replacing the mean by
the median of the 24 differences gives -0.020%,
-0.002% and -0.033% for 1304562, 0214563 and
1305642 respectively. Only 9, 11 and 6 differences
were positive. Retain the original in-set order.

