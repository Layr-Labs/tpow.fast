# Higher-clock comparison of paired products

## Hypothesis before testing, 2026-12-19 UTC

The official worker e981753c gained 0.1923% against 309ce9e3
in two separate measurements on the 400 W NVL. Under direct
development comparison at 310 W its improvement was 1.890%.
The two official medians were 1412.78 and 1391.48 MHz. Using
those clock reports to normalize the throughput gives a decrease
in work per cycle, but the counters cover more than the time in
the kernels. There is no direct measure of idle cycles in those
files. The earlier [controlled frequency comparison](stationarysix.md)
found an inferior result with six main groups at higher clocks.
Check for a similar reversal in the new seven-group version.

Run unmodified workers, the [timing probes](shortcycles.md)
and an Nsight Systems trace at higher SM clocks. Compare complete
workers with the same compiler, quantify the marginal effect of
each pair and check for expensive replay of independent readers.
In particular, measure how long the separate group of four
takes after the last large group in the projection. An additional
delay above 100 µs at 1600 MHz would be material in a pair that
takes about 8 ms. Separate measured speed from the instrumented
observations. The aim is to identify work that could recover at
least one percent overall. An SXM in its default configuration
differs in cache size, power, clocks and memory bandwidth from
the target NVL. It is a test of the sensitivity of the schedule.
No GPU settings change.

## Cases

The workers were built with CUDA 13.4.92, except ready43 and
r101stage with CUDA 12.8.93. All target sm_90a and use CUTLASS v3.9.2.
The two submitted versions are ready43 and x101s, with
r101stage from the same source as x101s. p86a has the longer
projected pair and the original opening. o88a adds the longer
opening. x101i shortens the opening, x101s shortens the
projection as well, and c102g adds per-column credits.
Use the same order within each pair and reverse it for the
second member. Match all output bytes on each fresh request.
Each comparison uses the mean percentage gain of the paired
sums and the standard error in percentage points.

The isolated test uses the same [CUDA 12.8.93 probes](shortcycles.md)
plus cp96i built from sc94i with the same time stamps. In contrast
to cp96c, cp96i uses one row of lead for the four rotating blocks.
It compiled with 168 registers and neither spills nor C751 warnings.
Run a fresh output verification before recording stamps. Compare
the unmodified isolated versions separately, excluding the timing
instructions. All measurements are development comparisons.

## Control

NVIDIA H100 80GB HBM3 at its 700 W default, driver 595.112.07, Xeon
Platinum 8468, 2026-12-19 UTC.
The active track uses a different H100 model. Use 1,979 TOPS as
the nominal dense peak here. The untouched fdb2f20 worker built
with CUDA 13.4.92 passed its known-answer check and measured a
median of 1,680.318 TOPS, 84.91% of peak on two 4,194,304-unit
calls. Spread 0.377%, median 1,620 MHz and 697.85 W, maximum
56 °C and 0.0074 CPU cores, mask 0x4.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 65 python3 -u /workspace/mirror.py orig`

## Complete workers

All seven builds passed the 512-unit known answer and matched on the
full output bytes for each of the ten measured passes at 1,013,760
units. The median sampled clock for both the control and x101s
was 1620 MHz. All builds with paired products lost to the control
in all five pairs.

```
REPS=5 UNITS=1013760 WARM=0 GATE=77 timeout -k2 188 python3 -u /workspace/mirror.py ready43 x101s x101i p86a o88a c102g r101stage
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q105time | ready43 | 10 | 1661.817 | 83.97 | 1.797 | 1620.00 | 697.17 | 68 | 0x4 | 0.0154 | +0.000 | 0.000 | 0/5 |
| q105time | x101s | 10 | 1637.793 | 82.76 | 1.021 | 1620.00 | 697.71 | 69 | 0x4 | 0.0150 | -1.588 | 0.173 | 0/5 |
| q105time | x101i | 10 | 1635.823 | 82.66 | 1.100 | 1623.75 | 697.99 | 69 | 0x4 | 0.0149 | -1.659 | 0.101 | 0/5 |
| q105time | p86a | 10 | 1649.328 | 83.34 | 0.880 | 1635.00 | 698.04 | 69 | 0x4 | 0.0151 | -0.914 | 0.137 | 0/5 |
| q105time | o88a | 10 | 1637.846 | 82.76 | 0.759 | 1623.75 | 697.57 | 69 | 0x4 | 0.0150 | -1.690 | 0.181 | 0/5 |
| q105time | c102g | 10 | 1640.302 | 82.89 | 1.185 | 1623.75 | 697.67 | 69 | 0x4 | 0.0150 | -1.460 | 0.194 | 0/5 |
| q105time | r101stage | 10 | 1641.266 | 82.93 | 0.903 | 1620.00 | 698.78 | 68 | 0x4 | 0.0150 | -1.389 | 0.166 | 0/5 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q105time | x101i | x101s | -0.072 | 0.108 | 1/5 | -0.309 | +0.325 |
| q105time | o88a | x101i | -0.032 | 0.155 | 3/5 | -0.410 | +0.263 |
| q105time | p86a | o88a | +0.790 | 0.061 | 5/5 | +0.692 | +1.026 |
| q105time | x101i | p86a | -0.751 | 0.135 | 0/5 | -0.973 | -0.281 |
| q105time | c102g | x101s | +0.130 | 0.059 | 4/5 | -0.070 | +0.279 |
| q105time | r101stage | x101s | +0.202 | 0.026 | 5/5 | +0.151 | +0.291 |

The earlier projected pair alone cost 0.914%. Changing the opening
as well, with the longer or shorter setup, cost a further 0.790%
and 0.751% relative to the single change. Compiler 12.8.93 was
ahead of 13.4.92 on this board by 0.202% on x101s. Neither the
compiler difference nor the additional credits explain the gap.

## Trace

The [layout scan](bundles.md) chose 0124563 in all ten passes.
The second choice was 0451263 at 19.28% more time in the proxy.

`timeout -k3 62 /workspace/scope/weights8 10 6 1057537 1 48 > data`

As in [the earlier traces](combinedtrace.md), this uses Nsight
Systems 2025.1.1 on the H100 80GB and one new request on each
of six builds with the same seed and offset. Compare the entire
4,866,048-byte output against the control. The GPU timings below
are medians in µs over 23 graph grids, with 22 observations for
the time to the next grid. The opening time ends when the third
product starts. Gap counts intervals inside a grid with no
embedding or hidden kernels. Late columns show the signed time
from the end of the main grid to the end of its separate group
of readers, for the opening, projection and extra group of four.
For the group of four also show start relative to the start of
the main grid and time between its two launches. Retry is the
maximum time of any single cleanup or replay kernel.

```sh
set -euo pipefail
exec 9>/tmp/tpow-bench.lock; flock -x 9
ulimit -c 0
date -u
python3 - <<'PY' > request
import secrets
print("PARAMS d=4096 L=4 e=64 h=32 m=16")
print("RUN",secrets.token_hex(32),secrets.randbelow(1<<40),304128)
PY
export PATH=/opt/nvidia/nsight-compute/2025.1.1/host/target-linux-x64:$PATH
nsys --version | head -1
for f in ready43 x101s x101i p86a o88a c102g; do
    echo "$f"
    timeout -k3 35 nsys profile --cuda-graph-trace=node --sample=none --cpuctxsw=none --trace=cuda --export=sqlite --force-overwrite=true -o "$f" /workspace/bin/"$f" <request > "$f.raw" 2> "$f.stderr" || { tail -5 "$f.stderr";exit 1; }
done
```

All six outputs matched SHA-256
`48cd71fe8655596497cf5dd5816a5378a1213d68a84960aca3a9dccfc1f959c0`.

| Worker | Grid | Gap | Next | Opening | Final pair | Opening late | Final late | Four late | Start | Between | Retry |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ready43 | 15832.46 | 6.75 | 9.39 | 8070.20 | 7768.47 | – | – | – | – | – | – |
| x101s | 15954.86 | 27.84 | 6.83 | 8122.32 | 7831.57 | 7.87 | 27.62 | -59.07 | 1.25 | 0.32 | 3.33 |
| x101i | 16065.00 | 29.34 | 8.00 | 8124.15 | 7921.23 | 7.74 | 144.13 | – | – | – | 4.74 |
| p86a | 15944.58 | 8.54 | 9.23 | 7963.67 | 7941.94 | – | 142.98 | – | – | – | 1.57 |
| o88a | 16169.99 | 31.04 | 10.42 | 8195.47 | 8000.05 | 35.52 | 139.23 | – | – | – | 3.90 |
| c102g | 15881.44 | 28.96 | 7.33 | 8075.51 | 7804.43 | 9.22 | 70.43 | -53.47 | 1.25 | 0.32 | 4.06 |


The proposed explanation based on the separate four blocks in x101s
does not fit this trace. They finished 59 µs early by the median.
The sixteen other side blocks finished 28 µs late. Older versions
with a combined twenty blocks had a much larger delay around 140 µs.
None had a long retry. Additional uncovered time in x101s was about
21 µs over 16 ms. These are single profiled runs on each version.

## Instrumented groups

Use the group IDs and columns from [the cycle probes](shortcycles.md).
Each build passed the comparison on initial and four more inputs for all
830,472,192 bytes at the opening or all 25,952,256 bytes for projection.
There are twelve readings per group. Include cp96i as a timing version of
sc94i.

```
DIRECT=1 VERIFY=1 RAND=1054219 timeout -k2 47 /workspace/scope/rd96f 1 4 0 fepr0_0124563_8_0 cp96i_0124563_8_0 cp96a_0124563_8_0 cp96h_0124563_8_0 cp96b_0124563_8_0 cp96c_0124563_8_0 cp96d_0124563_8_0 cp96e_0124563_8_0
DIRECT=1 STAMPS=1 RAND=1054237 timeout -k2 47 /workspace/scope/rd96f 9 12 0 cp96i_0124563_8_0 cp96a_0124563_8_0 cp96h_0124563_8_0 cp96b_0124563_8_0 cp96c_0124563_8_0 cp96d_0124563_8_0 cp96e_0124563_8_0 >data
```

| Test | Group | Samples | Start | End | Cycles | Max cycles | MHz | Last vs first |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cp96a | 0 | 12 | -0.1 | 7397.0 | 51006.4 | 51041.4 | 1598.5 | 0.0 |
| cp96a | 1 | 12 | -0.1 | 7401.1 | 51060.5 | 51083.4 | 1599.5 | 4.1 |
| cp96a | 2 | 12 | -0.4 | 7371.0 | 50866.5 | 50867.2 | 1600.0 | -26.4 |
| cp96a | 3 | 12 | -0.4 | 7359.4 | 50784.4 | 50785.4 | 1600.0 | -38.1 |
| cp96a | 4 | 12 | 1.1 | 7373.8 | 50823.0 | 50852.0 | 1599.0 | -23.0 |
| cp96a | 5 | 12 | 1.5 | 7402.1 | 51001.4 | 51001.7 | 1599.5 | 2.4 |
| cp96b | 0 | 12 | -0.0 | 7929.7 | 51004.4 | 51070.7 | 1647.5 | 0.0 |
| cp96b | 1 | 12 | 0.1 | 7933.7 | 51079.1 | 51120.4 | 1649.0 | 3.8 |
| cp96b | 2 | 12 | -0.5 | 7904.5 | 50942.8 | 50943.3 | 1649.0 | -25.3 |
| cp96b | 3 | 12 | -0.5 | 7892.7 | 50864.8 | 50865.2 | 1649.0 | -37.0 |
| cp96b | 4 | 12 | 3.1 | 7906.3 | 50846.1 | 50919.4 | 1648.0 | -22.3 |
| cp96b | 5 | 12 | 3.3 | 7956.4 | 51162.4 | 51162.7 | 1648.5 | 14.8 |
| cp96c | 0 | 12 | -0.0 | 8216.3 | 50656.2 | 50673.3 | 1577.5 | 0.0 |
| cp96c | 1 | 12 | -0.0 | 8220.4 | 50696.3 | 50713.6 | 1578.0 | 4.1 |
| cp96c | 2 | 12 | -0.5 | 8191.8 | 50576.6 | 50576.8 | 1578.5 | -22.0 |
| cp96c | 3 | 12 | -0.4 | 8178.6 | 50447.8 | 50449.0 | 1578.5 | -37.7 |
| cp96c | 4 | 12 | 3.0 | 8200.5 | 50582.5 | 50652.0 | 1577.5 | -1.0 |
| cp96c | 5 | 12 | 3.2 | 8254.4 | 50930.5 | 50931.2 | 1577.5 | 42.9 |
| cp96d | 0 | 12 | -0.1 | 8000.4 | 51065.4 | 51107.6 | 1637.5 | 0.0 |
| cp96d | 1 | 12 | -0.1 | 8004.5 | 51130.6 | 51149.4 | 1639.0 | 4.1 |
| cp96d | 2 | 12 | -0.7 | 7975.0 | 50996.1 | 50996.7 | 1641.5 | -24.8 |
| cp96d | 3 | 12 | -0.6 | 7963.4 | 50890.1 | 50891.3 | 1641.5 | -37.1 |
| cp96d | 4 | 12 | 2.5 | 8059.7 | 51043.8 | 51160.2 | 1638.0 | 15.4 |
| cp96d | 5 | 12 | 2.8 | 8072.0 | 51254.9 | 51255.1 | 1637.0 | 32.5 |
| cp96e | 0 | 12 | -0.1 | 8063.3 | 50960.4 | 50995.2 | 1617.5 | 0.0 |
| cp96e | 1 | 12 | -0.0 | 8067.1 | 51003.1 | 51027.0 | 1618.5 | 4.0 |
| cp96e | 2 | 12 | -0.4 | 8040.0 | 50830.9 | 50831.3 | 1619.0 | -25.4 |
| cp96e | 3 | 12 | -0.4 | 8026.2 | 50753.2 | 50753.7 | 1619.0 | -37.6 |
| cp96e | 4 | 12 | 3.1 | 8041.9 | 50784.0 | 50817.0 | 1618.0 | -24.0 |
| cp96e | 5 | 12 | 3.4 | 8095.4 | 51035.4 | 51040.9 | 1618.5 | 18.9 |
| cp96h | 0 | 12 | -0.0 | 7326.2 | 50916.9 | 50937.8 | 1612.0 | 0.0 |
| cp96h | 1 | 12 | 0.4 | 7330.1 | 50954.3 | 50977.7 | 1612.5 | 3.9 |
| cp96h | 2 | 12 | -0.4 | 7300.7 | 50782.3 | 50782.6 | 1611.5 | -25.6 |
| cp96h | 3 | 12 | -0.3 | 7288.6 | 50694.9 | 50695.8 | 1611.5 | -37.7 |
| cp96h | 4 | 12 | 2.4 | 7302.7 | 50722.4 | 50786.6 | 1611.5 | -22.1 |
| cp96h | 5 | 12 | 2.5 | 7346.3 | 51040.9 | 51041.5 | 1611.5 | 16.7 |
| cp96i | 0 | 12 | -0.0 | 8041.9 | 50677.9 | 50698.4 | 1613.0 | 0.0 |
| cp96i | 1 | 12 | -0.2 | 8045.8 | 50709.0 | 50752.1 | 1613.0 | 4.1 |
| cp96i | 2 | 12 | -0.4 | 8022.2 | 50590.0 | 50590.3 | 1612.0 | -21.8 |
| cp96i | 3 | 12 | -0.3 | 8004.7 | 50477.8 | 50478.7 | 1612.5 | -37.2 |
| cp96i | 4 | 12 | 3.2 | 8030.4 | 50529.9 | 50638.6 | 1612.0 | -6.8 |
| cp96i | 5 | 12 | 3.4 | 8106.8 | 51045.9 | 51046.3 | 1612.5 | 54.4 |

```
VERIFY=1 RAND=1055219 timeout -k2 47 /workspace/scope/rd96p 1 4 1 prhead0_0124563_8_0 cp96j_0124563_8_0 cp96k_0124563_8_0 cp96l_0124563_8_0 cp96m_0124563_8_0 cp96n_0124563_8_0 cp96o_0124563_8_0
STAMPS=1 RAND=1055237 timeout -k2 47 /workspace/scope/rd96p 9 12 1 cp96j_0124563_8_0 cp96k_0124563_8_0 cp96l_0124563_8_0 cp96m_0124563_8_0 cp96n_0124563_8_0 cp96o_0124563_8_0 >data
```

| Test | Group | Samples | Start | End | Cycles | Max cycles | MHz | Last vs first |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cp96j | 0 | 12 | -0.0 | 7142.0 | 51741.2 | 51795.0 | 1673.0 | 0.0 |
| cp96j | 1 | 12 | -0.0 | 7117.8 | 51639.6 | 51675.7 | 1676.0 | -24.2 |
| cp96j | 4 | 12 | 0.7 | 7180.1 | 51892.8 | 52019.6 | 1674.0 | 36.1 |
| cp96j | 5 | 12 | 0.8 | 7294.3 | 52602.3 | 52602.9 | 1673.5 | 150.4 |
| cp96k | 0 | 12 | 0.0 | 7160.3 | 51677.6 | 51726.1 | 1666.5 | 0.0 |
| cp96k | 1 | 12 | -0.2 | 7136.2 | 51570.0 | 51634.1 | 1669.0 | -24.1 |
| cp96k | 4 | 12 | 0.9 | 7205.5 | 51851.8 | 51988.9 | 1667.0 | 38.0 |
| cp96k | 5 | 12 | 0.9 | 7322.0 | 52609.2 | 52609.9 | 1667.5 | 153.9 |
| cp96l | 0 | 12 | -0.0 | 7927.4 | 51864.5 | 51895.9 | 1622.5 | 0.0 |
| cp96l | 1 | 12 | -0.4 | 7902.4 | 51745.3 | 51754.1 | 1624.0 | -25.0 |
| cp96l | 4 | 12 | 0.4 | 7910.4 | 51733.1 | 51788.2 | 1623.0 | -17.1 |
| cp96l | 5 | 12 | 0.4 | 3949.6 | 51712.2 | 51719.1 | 1623.5 | -3982.0 |
| cp96l | 6 | 12 | 3953.3 | 7990.2 | 52825.6 | 52826.1 | 1621.0 | 69.1 |
| cp96m | 0 | 12 | 0.0 | 7967.9 | 51786.6 | 51833.9 | 1611.0 | 0.0 |
| cp96m | 1 | 12 | -0.3 | 7942.8 | 51677.6 | 51694.1 | 1611.5 | -25.1 |
| cp96m | 4 | 12 | 0.4 | 7949.8 | 51654.6 | 51736.6 | 1611.5 | -15.2 |
| cp96m | 5 | 12 | 0.7 | 3983.8 | 51741.9 | 51743.3 | 1609.0 | -3988.0 |
| cp96m | 6 | 12 | 3986.9 | 8044.0 | 52801.4 | 52802.0 | 1611.5 | 76.6 |
| cp96n | 0 | 12 | -0.0 | 7700.1 | 52031.0 | 52065.1 | 1676.0 | 0.0 |
| cp96n | 1 | 12 | -0.2 | 7676.0 | 51925.8 | 51949.5 | 1678.5 | -24.1 |
| cp96n | 4 | 12 | 0.4 | 7684.9 | 51919.5 | 51974.6 | 1677.5 | -16.6 |
| cp96n | 5 | 12 | 0.4 | 3848.3 | 52012.2 | 52013.2 | 1676.5 | -3851.2 |
| cp96n | 6 | 12 | 3852.0 | 7766.0 | 52940.3 | 52941.0 | 1678.5 | 67.5 |
| cp96o | 0 | 12 | 0.0 | 7933.1 | 51850.0 | 51876.3 | 1619.0 | 0.0 |
| cp96o | 1 | 12 | -0.1 | 7908.4 | 51723.9 | 51749.5 | 1620.0 | -24.8 |
| cp96o | 4 | 12 | 0.6 | 7919.7 | 51735.5 | 51786.6 | 1620.0 | -17.2 |
| cp96o | 5 | 12 | 0.9 | 3957.1 | 51801.8 | 51806.1 | 1619.0 | -3973.0 |
| cp96o | 6 | 12 | 3960.8 | 7964.5 | 52376.8 | 52379.4 | 1621.0 | 32.1 |

In isolation the extra four blocks in cp96i arrived 54 µs late and
the last four in cp96l arrived 69 µs late. That last result has
the opposite sign from the complete worker's graph trace. The
instrumentation, compiler, host sequence and input change between
these tests. In cp96l the producer cost about 51,865 cycles per
visit. In cp96i the cost was about 50,678. Compare with the
49,152-cycle arithmetic floor. The opening and projection have
different overheads.

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1979 TOPS.

`DIRECT=1 RAND=1053445 timeout -k3 64 /workspace/scope/rd55 16 16 0 sc94i_0124563_8_0 sc94b_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 fepr0_0124563_8_0 sc94a_0124563_8_0 sc94h_0124563_8_0 sc94f_0124563_8_0`

102 samples, 1605.0 MHz, 698.87 W, 68 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_0124563_8_0 | 1631.82 | 82.46 | 6.98 | +1.771 | 0.556 |
| sf87a_0124563_8_0 | 1610.70 | 81.39 | 4.94 | +0.599 | 0.522 |
| sf87h_0124563_8_0 | 1619.30 | 81.82 | 5.85 | +0.515 | 0.566 |
| sc94f_0124563_8_0 | 1609.10 | 81.31 | 6.27 | +0.367 | 0.675 |
| sc94i_0124563_8_0 | 1613.90 | 81.55 | 5.00 | +0.000 | 0.000 |
| sc94b_0124563_8_0 | 1607.44 | 81.22 | 7.34 | -0.147 | 0.672 |
| sc94a_0124563_8_0 | 1606.31 | 81.17 | 7.04 | -0.172 | 0.694 |
| sc94h_0124563_8_0 | 1610.79 | 81.39 | 8.10 | -0.182 | 0.675 |

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1054236 timeout -k3 64 /workspace/scope/rd54 16 16 1 sc95a_0124563_8_0 sc95h_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 prhead0_0124563_8_0 sc95e_0124563_8_0 sc95f_0124563_8_0 sc95p_0124563_8_0`

98 samples, 1635.0 MHz, 697.39 W, 69 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0124563_8_0 | 1684.19 | 85.10 | 7.90 | +1.492 | 0.314 |
| sc95h_0124563_8_0 | 1656.29 | 83.69 | 2.84 | +0.103 | 0.328 |
| sc95a_0124563_8_0 | 1651.38 | 83.45 | 3.83 | +0.000 | 0.000 |
| sc95e_0124563_8_0 | 1655.80 | 83.67 | 6.49 | -0.003 | 0.231 |
| sc95p_0124563_8_0 | 1650.64 | 83.41 | 6.34 | -0.057 | 0.412 |
| sc95f_0124563_8_0 | 1654.30 | 83.59 | 3.93 | -0.068 | 0.287 |
| rf85a_0124563_8_0 | 1647.38 | 83.24 | 5.37 | -0.232 | 0.200 |
| rf85h_0124563_8_0 | 1646.55 | 83.20 | 3.97 | -0.630 | 0.497 |

## Decision

The slowdown at high clocks holds in both isolated products.
Independent launches gained 1.771% in the opening and 1.492% in
the projection, with SE 0.556 and 0.314 respectively. In the
complete worker x101s lost 1.588% compared with ready43 on the SXM. This
is a different
operating condition. Retain the prior paired entry as a control
at 310 W, and the independent workers as controls at high clocks.
The evidence does not justify a dispatch choice based on the
board model. Focus on the cost in cycles of the cooperative
handoffs and the last part of the projection. No solver change.
