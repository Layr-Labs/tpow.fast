# Balancing final-product work

## Hypothesis before editing, 2026-12-19 UTC

The trace in [lastpair.md](lastpair.md) showed unused time on the twenty
independent blocks in the final pair. Increase their coverage to allow one
fewer synchronous step across the device. At about 50 us per step on the
development board this could save 0.3 to 0.4% on the pair, or close to
0.2% on a worker. For example, take all 258 available prefix tile rows on
the side, 206 in the sixteen fixed-column blocks and another 52 using four
blocks doing four sweeps of the same rows. The tail has 198 rows and takes
exactly 24 steps. Compare against both ordinary and unmodified paired
products. Verify all storage offsets as well as output bytes on the
device.

## Design and host checks

For each configuration the rows covered by the prefix plus four times P
cover all 1056 rows of 192 tokens in the first product. Three of the four
rows per step are handed to the consumer. The direct row extends the
prefix by P, leaving the suffix input available at an even row. The second
product computes three times C rows in the main kernel, a plus d rows on
the side and the rest in the suffix. The sixteen side blocks each cover
one column and the other four cover four columns each, alternating
direction. X specifies the multicast split as in
[projectedpair.md](projectedpair.md). All fourteen variants have a total
of 256 steps on the critical path before stalls. The two paired controls
and fixed grids are the same binaries as the earlier probes.

| Module | Prefix | P | C | Suffix | First rows | Suffix start | a | d | Lead | X |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| brproj1 | 32 | 198 | 200 | 24 | 264 | 264 | 207 | 51 | 2 | 0 |
| brproj2 | 32 | 198 | 200 | 24 | 264 | 264 | 206 | 52 | 2 | 0 |
| brproj3 | 32 | 198 | 199 | 25 | 264 | 256 | 203 | 50 | 1 | 0 |
| brproj4 | 32 | 198 | 199 | 25 | 264 | 256 | 202 | 51 | 1 | 0 |
| brproj5 | 33 | 196 | 198 | 25 | 272 | 262 | 205 | 51 | 2 | 0 |
| brproj6 | 33 | 196 | 198 | 25 | 272 | 262 | 204 | 52 | 2 | 0 |
| brproj7 | 33 | 196 | 197 | 26 | 272 | 254 | 201 | 50 | 1 | 0 |
| brproj8 | 34 | 194 | 196 | 26 | 280 | 260 | 204 | 50 | 2 | 0 |
| brproj9 | 34 | 194 | 195 | 27 | 280 | 252 | 200 | 49 | 1 | 0 |
| brproj10 | 35 | 192 | 194 | 27 | 288 | 258 | 202 | 50 | 2 | 0 |
| brproj11 | 32 | 198 | 200 | 24 | 264 | 264 | 207 | 51 | 1 | 0 |
| brproj12 | 32 | 198 | 200 | 24 | 264 | 264 | 206 | 52 | 2 | 1 |
| brproj13 | 33 | 196 | 198 | 25 | 272 | 262 | 205 | 51 | 2 | 1 |
| brproj14 | 34 | 194 | 196 | 26 | 280 | 260 | 204 | 50 | 2 | 1 |

`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links57a.cpp -o links57a && ./links57a` with the worker's schedule helpers passed 490 layout cases. Checked 16558080 output tiles, 264929280 stages and 74457600 peer checks. All dependency graphs were acyclic.

Using the same CUDA 12.8.93 build as the [projection
probes](projectedpair.md), all 14 modules for sm_90a compiled without
spills, stack frames or C7519. The cooperative kernel used 158 registers
with lead two and 159 with lead one. The SASS check in
[handoff.md](handoff.md) reported no candidates for a uniform-register
conflict.

## GPU tests

EPYC 9454 and H100 NVL at the provider's 310 W limit, driver 595.112.13.
The original fdb2f20 worker first ran `REPS=1 UNITS=4194304 WARM=0 GATE=55
timeout -k2 78 python3 -u /workspace/mirror.py orig`. Two calls gave a
1003.330 TOPS median, 60.06% peak and 0.160% spread. Median 1005 MHz,
308.19 W, maximum 52 C, reason mask 0x4 and maximum 0.0066 cores. The
layout probe `timeout -k3 62 /workspace/scope/weights8 10 6 575623 1 48 >
data` picked 0124563 in all ten passes.

Matched all 25952256 bytes against ordinary products on the initial input
and five fresh inputs with independent changes to the intermediate scratch
bytes. Candidate names in the command include the three controls.

`VERIFY=1 RAND=578624 timeout -k2 24 /workspace/scope/rd54 1 5 1 prhead0_0124563_8_0 prhead1_0124563_8_0 prhead7_0124563_8_0 brproj1_0124563_8_0 brproj2_0124563_8_0 brproj3_0124563_8_0 brproj4_0124563_8_0 brproj5_0124563_8_0 brproj6_0124563_8_0 brproj7_0124563_8_0 brproj8_0124563_8_0 brproj9_0124563_8_0 brproj10_0124563_8_0 brproj11_0124563_8_0 brproj12_0124563_8_0 brproj13_0124563_8_0 brproj14_0124563_8_0`

The tables use the same event timing of a pair of matrix products as the
projection probes, with the head operation included in the elapsed time.
The table shows median effective TOPS, fraction of 1670.5 peak, full
spread as a percentage of median and mean percent change of consecutive
forward and reverse pairs relative to the first module in the command. SE
is in percentage points. No CPU accounting in these device tests. All
results are development measurements.

`RAND=574343 timeout -k3 157 /workspace/scope/rd54 24 14 1 prhead0_0124563_8_0 prhead1_0124563_8_0 prhead7_0124563_8_0 brproj1_0124563_8_0 brproj2_0124563_8_0 brproj3_0124563_8_0 brproj4_0124563_8_0 brproj5_0124563_8_0 brproj6_0124563_8_0 brproj7_0124563_8_0 brproj8_0124563_8_0 brproj9_0124563_8_0 brproj10_0124563_8_0 brproj11_0124563_8_0 brproj12_0124563_8_0 brproj13_0124563_8_0 brproj14_0124563_8_0`

434 samples, 1095.0 MHz, 307.63 W, 66 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| brproj6_0124563_8_0 | 1034.72 | 61.94 | 2.34 | +1.242 | 0.211 |
| brproj5_0124563_8_0 | 1037.16 | 62.09 | 2.28 | +1.174 | 0.395 |
| brproj3_0124563_8_0 | 1035.52 | 61.99 | 2.63 | +1.133 | 0.257 |
| brproj7_0124563_8_0 | 1034.64 | 61.94 | 2.40 | +1.050 | 0.173 |
| brproj4_0124563_8_0 | 1035.25 | 61.97 | 2.57 | +1.033 | 0.296 |
| brproj8_0124563_8_0 | 1030.83 | 61.71 | 1.81 | +0.947 | 0.408 |
| brproj13_0124563_8_0 | 1034.58 | 61.93 | 2.94 | +0.931 | 0.212 |
| brproj10_0124563_8_0 | 1032.46 | 61.81 | 2.11 | +0.922 | 0.403 |
| brproj11_0124563_8_0 | 1033.52 | 61.87 | 2.65 | +0.889 | 0.205 |
| brproj9_0124563_8_0 | 1029.94 | 61.65 | 2.11 | +0.869 | 0.293 |
| prhead1_0124563_8_0 | 1034.46 | 61.92 | 2.17 | +0.836 | 0.335 |
| brproj2_0124563_8_0 | 1032.20 | 61.79 | 2.99 | +0.819 | 0.283 |
| brproj1_0124563_8_0 | 1033.24 | 61.85 | 2.23 | +0.805 | 0.432 |
| brproj12_0124563_8_0 | 1032.01 | 61.78 | 2.50 | +0.773 | 0.395 |
| brproj14_0124563_8_0 | 1028.48 | 61.57 | 2.11 | +0.760 | 0.387 |
| prhead7_0124563_8_0 | 1031.27 | 61.73 | 2.33 | +0.718 | 0.330 |
| prhead0_0124563_8_0 | 1023.00 | 61.24 | 3.41 | +0.000 | 0.000 |

The two largest initial changes against prhead1 itself were +0.406%, SE
0.195, for brproj6 and +0.334%, SE 0.155, for brproj5. Include both and
three alternatives in a longer comparison against that control.

The direct-launch memcheck reported zero errors on all 17 modules. Every
new scheme also passed both byte comparisons under graphs on every layout
in the scan, 491 modules including the reference. For reproducibility the
second command expands the list in this order.

```
VERIFY=1 DIRECT=1 RAND=577892 timeout -k2 55 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd54 1 1 1 prhead0_0124563_8_0 prhead1_0124563_8_0 prhead7_0124563_8_0 brproj1_0124563_8_0 brproj2_0124563_8_0 brproj3_0124563_8_0 brproj4_0124563_8_0 brproj5_0124563_8_0 brproj6_0124563_8_0 brproj7_0124563_8_0 brproj8_0124563_8_0 brproj9_0124563_8_0 brproj10_0124563_8_0 brproj11_0124563_8_0 brproj12_0124563_8_0 brproj13_0124563_8_0 brproj14_0124563_8_0
args=(prhead0_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for i in {1..14}; do args+=("brproj${i}_${o}_8_0"); done
done
VERIFY=1 RAND=575815 timeout -k2 59 /workspace/scope/rd54 1 1 1 "${args[@]}"
```

`RAND=577084 timeout -k3 157 /workspace/scope/rd54 37 20 1 prhead1_0124563_8_0 prhead7_0124563_8_0 prhead0_0124563_8_0 brproj6_0124563_8_0 brproj5_0124563_8_0 brproj7_0124563_8_0 brproj3_0124563_8_0 brproj13_0124563_8_0`

436 samples, 1095.0 MHz, 307.68 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead1_0124563_8_0 | 1022.24 | 61.19 | 2.04 | +0.000 | 0.000 |
| brproj13_0124563_8_0 | 1023.10 | 61.25 | 1.94 | -0.022 | 0.062 |
| brproj5_0124563_8_0 | 1023.34 | 61.26 | 1.84 | -0.072 | 0.066 |
| prhead7_0124563_8_0 | 1023.31 | 61.26 | 1.12 | -0.082 | 0.081 |
| brproj6_0124563_8_0 | 1022.12 | 61.19 | 1.79 | -0.117 | 0.067 |
| brproj7_0124563_8_0 | 1022.02 | 61.18 | 1.63 | -0.132 | 0.057 |
| brproj3_0124563_8_0 | 1021.19 | 61.13 | 1.87 | -0.237 | 0.090 |
| prhead0_0124563_8_0 | 1015.34 | 60.78 | 2.69 | -0.726 | 0.074 |

Reverted. The ten-pair repeat against the unchanged projected pair put all
five changes below it. The early advantage of brproj6 reversed to -0.117%,
SE 0.067. A count of iterations saved does not predict timing closely
enough to move a worker to this schedule.
