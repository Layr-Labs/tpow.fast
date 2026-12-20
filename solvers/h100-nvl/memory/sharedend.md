# Dividing one end row between launches

## Hypothesis before changes, 2026-12-19 UTC

The [middle pair](releaseworker.md) uses 257 steps to do the work of 256.
The 25-step suffix drops its final partial row and the 198-step producers
finish two steps early. The [two-phase attempt](twophases.md) achieved 256
steps but moved producers to the other four groups, with the opposite side
job to the original. Keep both weight sets fixed for a single cooperative
launch. Give all 112 main blocks and 20 independent blocks exactly 198
steps and give the ordinary ends 32 and 26 iterations. The extra eight
positions in the last four blocks of the shorter end and the last four
blocks of the independent pass can share one physical output row. That
removes the otherwise incomplete turn at each location. Every block then
performs 256 tiles. Expected gain on the paired products is at most about
0.39% from the step saving alone, with an added cost from extra
arithmetic, two turns of unequal length and keeping six fewer rows in the
rolling buffer.

Also compare exchanging both products' roles for the entire 198-step pass.
In one direction the four ordinary clusters are producing and all twenty
independent blocks are consuming. In the other the four clusters consume
and all twenty independent blocks produce. The latter is a chance to
reduce the time the three producing clusters spend waiting for reusable
slots. It runs with the same two fixed sets of weights in one long kernel.
In [the two phases](twophases.md), the twenty independent blocks were
working on the same weights as the larger of the two cluster groups
instead. Those results alone do not predict the relative performance of
the two fixed assignments here. Check all 35 physical placements and exact
coverage, especially the half-column groups, all retained panel turns and
the lifetime of every small-buffer slot.

## Mapping and checks

The end with 26 iterations covers rows of 192 starting at row tile zero.
Its last two pairs visit row tiles 208 through 214 in both directions and
then 208 through 213 in both directions. The 20 side blocks of the large
phase cover row tiles 264 through 461 with the first 16, and 263 down to
215 and back followed by 263 down to 214 and back with the last four. Thus
channels 0 through 2047 of row tile 214 are in the shorter end and 2048
through 4095 are with the side. The longer end has 32 iterations and
covers all columns of row tiles 204 through 467 in the other product.

Forward (f) begins with the long end. The first six inputs for the reader
come from 462 through 467. Producers use 0 through 197 as direct rows for
their fourth rank, and 198 through 203 at the end of the fast ranks.
Reverse (r) begins with the short end. The fourth rank of the reader gets
its inputs from 6 through 203 and the first six regular inputs are 0
through 5. The producers finish with 462 through 467. Both use a small
buffer starting at row tile 468 for the 588 shared rows. In both, a, p, d
and h denote the [notification protocols](releaseworker.md).

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check77.cpp -o check77 && ./check77
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" link77.cpp -o link77 && ./link77
```

The position and alias checks for both directions covered 70 placements,
2365440 tile positions, 37847040 stages and 24837120 peer checks. For
order 0124356 the eight graphs had 48254976 nodes and 96626240 edges with
no cycles. The separate count checks across all orders covered 6585600
publications and 2634240 returns. Compiled all eight end77 modules on CUDA
12.8.93 with the [two-phase commands](twophases.md). The main pair used
159 registers for forward a, p, d and 158 otherwise. All had 32 static
IGMMA and six WARPGROUP.DEPBAR instructions, no spills, C751 warnings or
flagged uniform overlap on the polling branches.

## Measurements

NVIDIA H100 NVL at the default 310 W, driver 595.112.07, Xeon Platinum
8452Y, no clock or power adjustments. Started with fdb2f20 built for
sm_90a using CUDA 13.4.92. All KATs passed. Rates were 1006.132 and
1002.843 TOPS, median 1004.487, 60.13% of nominal, spread 0.327%, 982.50
MHz, 308.35 W, 45 C maximum, mask 0x4, maximum 1.7423 cores. The 48-visit
placement test selected 0124563 on nine of ten passes.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 778854 1 48 > data
args=(pairfour_0124356_8_0 troll12_0124356_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356;do
    for k in end77fa end77fh end77fp end77fd end77ra end77rh end77rp end77rd;do args+=("${k}_${o}_8_0");done
done
VERIFY=1 RAND=776257 timeout -k2 55 /workspace/scope/rd46 1 1 0 "${args[@]}"
VERIFY=1 RAND=770928 timeout -k2 53 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 lp69a7_0124563_8_0 end77fa_0124563_8_0 end77fh_0124563_8_0 end77fp_0124563_8_0 end77fd_0124563_8_0 end77ra_0124563_8_0 end77rh_0124563_8_0 end77rp_0124563_8_0 end77rd_0124563_8_0
```

All 282 full-size byte comparisons agreed on all 830472192 bytes. The ten
cases under memcheck also agreed on the fresh input, zero errors. CUDA
events timed the pair only. Report median TOPS and range over median for
each entry, with the change computed as the mean of paired sums ratios
against the first entry minus one. SE is in percentage points. No worker
or host CPU accounting. The independent control pairfour and existing
buffered lp69a7 were compiled with the same CUDA 12.8.93 as the new
versions.

The first screen put all eight ahead of the old buffered control. The
first four pairs in a longer measurement did not confirm that result.
Check the duration of a main step as in [latepublish.md](latepublish.md).
If a step took about 250 extra cycles over 198 iterations it would use the
entire saving of omitting one end iteration. The timestamps change the
kernel, so use them as a diagnostic only. Place the marker at the
beginning and after each iteration, accounting for all 198 visits on each
of the 132 blocks. Keep these probes entirely outside the worker.

## Graph comparison

`RAND=771234 timeout -k3 110 /workspace/scope/rd46 22 18 0 pairfour_0124563_8_0 lp69a7_0124563_8_0 end77fa_0124563_8_0 end77fh_0124563_8_0 end77fp_0124563_8_0 end77fd_0124563_8_0 end77ra_0124563_8_0 end77rh_0124563_8_0 end77rp_0124563_8_0 end77rd_0124563_8_0`

297 samples, 1005.0 MHz, 308.45 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| end77fh_0124563_8_0 | 1026.89 | 61.47 | 3.27 | +0.862 | 0.303 |
| end77fa_0124563_8_0 | 1024.16 | 61.31 | 4.62 | +0.757 | 0.145 |
| end77fd_0124563_8_0 | 1023.88 | 61.29 | 3.49 | +0.751 | 0.211 |
| end77rd_0124563_8_0 | 1023.81 | 61.29 | 3.17 | +0.666 | 0.159 |
| end77fp_0124563_8_0 | 1022.82 | 61.23 | 3.10 | +0.653 | 0.237 |
| end77ra_0124563_8_0 | 1021.63 | 61.16 | 3.77 | +0.540 | 0.177 |
| end77rh_0124563_8_0 | 1023.37 | 61.26 | 3.65 | +0.469 | 0.145 |
| end77rp_0124563_8_0 | 1021.93 | 61.18 | 3.91 | +0.452 | 0.114 |
| lp69a7_0124563_8_0 | 1018.76 | 60.99 | 3.48 | +0.173 | 0.158 |
| pairfour_0124563_8_0 | 1017.79 | 60.93 | 3.44 | +0.000 | 0.000 |

The longer repeat uses the existing release timing as its denominator.

`RAND=777148 timeout -k3 216 /workspace/scope/rd46 48 30 0 lp69a7_0124563_8_0 pairfour_0124563_8_0 end77fa_0124563_8_0 end77fh_0124563_8_0 end77fd_0124563_8_0 end77rd_0124563_8_0`

622 samples, 1005.0 MHz, 308.33 W, 56 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| lp69a7_0124563_8_0 | 1014.81 | 60.75 | 0.75 | +0.000 | 0.000 |
| end77fa_0124563_8_0 | 1012.99 | 60.64 | 0.66 | -0.139 | 0.041 |
| end77fh_0124563_8_0 | 1012.75 | 60.63 | 0.97 | -0.167 | 0.025 |
| end77fd_0124563_8_0 | 1012.44 | 60.61 | 1.39 | -0.197 | 0.061 |
| end77rd_0124563_8_0 | 1011.46 | 60.55 | 1.10 | -0.300 | 0.040 |
| pairfour_0124563_8_0 | 1004.09 | 60.11 | 0.82 | -1.000 | 0.054 |

The control recovered in the longer run. Each of the four alternatives
lost by more than twice its standard error relative to lp69a7. The range
of lp69a7 narrowed from 3.48% to 0.75%. Keep the older implementation
unless the diagnostics identify a way to recover more time.

## Interior timing

The three new instrumented variants built with 160 registers and no spills
or C751x diagnostics. Use the same timing marks as
[latepublish.md](latepublish.md). The group of four clusters, group of
three and independent blocks are denoted by 0, 4 and 7 respectively. The
two time columns are average start and latest finish in us. The cycle
columns are average, highest per-block mean, first and last half averages
excluding the outer eight visits, and highest group p99. These figures are
for the main pass. Record the last launch of each group of 20 and take
medians over 12 observations. The five versions including the control
agreed on both random input checks.

```
VERIFY=1 RAND=774903 timeout -k2 30 /workspace/scope/rd46 1 2 0 pairfour_0124563_8_0 fg60w69a_0124563_8_0 fg60w77fa_0124563_8_0 fg60w77fh_0124563_8_0 fg60w77rd_0124563_8_0
STAMPS=1 RAND=779410 timeout -k3 48 /workspace/scope/rd77 20 12 0 fg60w69a_0124563_8_0 fg60w77fa_0124563_8_0 fg60w77fh_0124563_8_0 fg60w77rd_0124563_8_0 >data
fg60w69a 0 0.0 10352.9 50253.1 50256.5 50005.9 50010.2 53264.0
fg60w69a 4 0.0 10408.0 50010.8 50017.0 49995.8 50000.8 50909.5
fg60w69a 7 0.5 10376.5 49792.0 49868.0 49781.5 49768.5 50448.0
fg60w77fa 0 0.0 10400.3 50432.2 50436.0 50197.0 50194.6 53365.5
fg60w77fa 4 -0.1 10355.2 50205.0 50206.5 50189.2 50176.8 51309.0
fg60w77fa 7 -0.1 10284.7 49834.0 49864.0 49800.5 49823.0 50483.0
fg60w77fh 0 0.0 10399.2 50498.9 50502.0 50270.6 50250.8 53002.0
fg60w77fh 4 0.0 10354.0 50255.0 50256.5 50250.5 50218.8 51132.0
fg60w77fh 7 -0.0 10286.3 49824.5 49877.5 49797.0 49797.0 50486.0
fg60w77rd 0 0.0 10508.8 51280.5 51293.5 51289.6 51279.5 52350.0
fg60w77rd 4 0.0 10552.2 51431.3 51458.0 51231.7 51224.0 53350.5
fg60w77rd 7 0.1 10243.4 49823.0 49857.0 49800.0 49804.0 50532.5
```

The cluster group with three readers went from 50010.8 cycles per tile to
50205.0 with fa or 50255.0 with fh. The producer group of four lost a
similar amount per tile. The new group that finishes last is the producer,
where the 198 steps have the same count as the original producer and
include a wait for the consumers. The side blocks finished well before
both in all three new versions. The reversed schedule had even higher
costs per visit. These are instrumented times and do not account for the
longer ordinary end pass.

Verdict is to keep lp69a7. Do not spend a full worker comparison on the
split row or promote the first short screen result.
