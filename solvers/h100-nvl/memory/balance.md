# Moving six tiles off the main grid

## Plan before changes, 2026-12-18

In the up0 cycle sampling on the four-row product in
[six.md](six.md), the last 20 blocks finished after
6,720 microseconds. The three main groups finished
after 7,077, 7,096 and 6,983. Try 137 main iterations
instead of 138. This moves three bands from the
cooperative part to the side. The side has two sections,
one of 16 blocks and one of four. Increase the first
from 128 steps to 134 and leave the latter at 128.
Also try 133 and 132. Vary the main ring size from
six to nine. The aim is to save at least one of
138 main iterations and lower the number of main
cycles by shortening the six-slot waits. Keep
the eight producers, two bias loads and all other
choices from tg12.

## Checks and timings

The same control on the same board as six.md applies.
The first-layer comparison command uses the same nvcc
flags, rd11 harness, telemetry and reversal procedure.
A generated host test command initially specified an
invalid C++18 option. The following corrected commands
passed on all four configurations. Each coverage test
included 840 cases and 227,082,240 stages. For each
variant all 64,680 events in the 35 dependency graphs
were processed. No spills or C751 diagnostics in the
GPU build.

```sh
g++ -std=c++17 -DQUAD=1 -O3 -Wall -Wextra check18.cpp -o check18 && ./check18
g++ -std=c++17 -O3 -Wall -Wextra dag18.cpp -o dag18 && ./dag18
VERIFY=1 RAND=98121 timeout -k2 20 /workspace/scope/rd11 1 18 0 ua0_0124563_8_0 ub0_0124563_8_0 ub1_0124563_8_0 ub2_0124563_8_0 ub3_0124563_8_0
```

All four candidates matched ua0 across all bytes
of 18 fresh inputs of 830,472,192 output bytes each.
ub0 and ub1 use six main slots. ub2 and ub3 use nine.
ub0 and ub3 use 134 and 128 side iterations, the others
use 133 and 132.

`RAND=1057 timeout -k3 49 /workspace/scope/rd11 34 26 0 ua0_0124563_8_0 ub0_0124563_8_0 ub1_0124563_8_0 ub2_0124563_8_0 ub3_0124563_8_0`

175 sensor samples for the job, median 1020.0 MHz, median 308.49 W, maximum 57.0 °C, mask 0x5. Checksum `551371b66e3cd6b5`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 969.80 | 58.05 | 5.22 | +0.000 | 0.000 |
| 1 | ub0_0124563_8_0 | 966.46 | 57.85 | 2.70 | -0.541 | 0.308 |
| 1 | ub1_0124563_8_0 | 966.77 | 57.87 | 3.41 | -0.380 | 0.196 |
| 1 | ub2_0124563_8_0 | 939.99 | 56.27 | 4.62 | -3.332 | 0.374 |
| 1 | ub3_0124563_8_0 | 935.44 | 56.00 | 6.45 | -3.444 | 0.112 |


All variants trailed ua0. The best, ub1, was 0.38%
behind with a standard error of 0.20 percentage points.
The nine-slot versions lost over 3%. Leave the original
138 main iterations and 128 side iterations in place.

