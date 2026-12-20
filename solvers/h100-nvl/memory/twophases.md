# Exchanging the larger and smaller cluster sets

## Before changes, 2026-12-19 UTC

The current middle pair keeps 594 out of 1056 rows of tiles in a sliding
buffer. It wins on the 310 W NVL and loses at high frequency. The earlier
attempts with an even split of the work had to reload more weights or to
fit a larger number of independent side blocks. Instead exchange the roles
of the four and three full cluster sets just once, in two successive
launches. Keep the 112 main blocks, 20 side blocks and fixed columns for
all main blocks throughout a launch. At 124 steps per launch, this should
stream 732 rows and keep the remaining 324 as ordinary intermediates.
Hypothesis for the pair is a gain of 0.3 to 0.7% in a bandwidth or power
limited run for the saving on the 138 extra rows. The third launch
boundary and unequal speeds of producers and consumers may erase it.

Ordinary prefix covers 0 to 32. In the first half, three producer rows and
three consumer rows move together with a two-step offset. The fourth row
supplies the other half. In the second half that fourth row is consumed
while the three producers end with two extra rows each for the ordinary
suffix. Put short direct transfers at the beginning and end of both phases
to avoid extra waits. Wait and post only for rows that actually use the
sliding buffer, including the final post in the first of the two direct
producer steps. Keep the original three per-block and alternate one
per-block protocols for comparison. Check all coverage, peer releases, row
turns and the dependency graph in both directions. Compare both ordinary
and rolling controls on fresh test data.

## Geometry, host checks and compilation

The prefix produces tile rows 0 to 32. The first six feed the first two
reader iterations and the other 27 are reserved for the suffix. In the
first half, rows 39 to 404 are shared, 405 to 410 carry over to the next
half and 777 to 900 are also for the second half. That half consumes these
and streams 411 to 776. It also produces 33 to 38 to complete the ordinary
suffix covering 6 through 38. Twenty independent blocks visit rows 901 to
1055, one layer in each half. The last two pairs have 31 iterations per
turn. Both activation and weight reuse must leave the K visit order intact
at each turn.

Versions a, h, p and d follow [the release study](releaseworker.md). Both
halves have 124 steps including 122 producer and 122 consumer steps on the
small buffer. Its starting rows are 40, 41 and 44 with a maximum of 20
columns, so no direct output can overlap the allocated address range in
either half. Synchronize before resetting the counters and starting the
second half.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check75.cpp -o check75 && ./check75
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" link75.cpp -o link75 && ./link75
for f in two75a two75h two75p two75d;do
    "$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin128/$f.so"
    "$tmp/cuda134/bin/cuobjdump" -sass "$tmp/bin128/$f.so" > "$tmp/bin128/$f.sass"
done
```

Checked 35 orders, 1182720 tiles, 18923520 transfers and 15554560 peer
checks. All physical addresses matched the respective opposite stage,
including the live tail of each rotating buffer. The eight issue graphs
for order 0124356 had 30220288 nodes and 60490560 edges and no cycles. The
separate count checks over both directions, 35 orders and four variants
covered 4099200 publications and 1639680 returns. Compiled with CUDA
12.8.93. All modules used 159 registers in the first half and 158 in the
second except h with 158 in both. Each direction has 32 static IGMMA and
six WARPGROUP.DEPBAR instructions. No spills, C751 warnings or suspect
uniform register overlaps in the polling check from [the earlier timing
comparison](returntiming.md).

## Measurements

Used the second 310 W H100 NVL from [the projected
worker](projectionworker.md), driver 595.112.07, alongside the same first
comparison against fdb2f20. The disposable weights selected 4012356 for 48
visits in ten of ten checks. This is separate from the position-only test
with all 35 orders. The graph comparison agreed across all 142 modules
including the two references, for fresh inputs and 830472192 output bytes.
The direct comparison under memcheck also passed, with zero errors.

```
timeout -k3 62 /workspace/scope/weights8 10 6 755673 1 48 > data
args=(pairfour_0124356_8_0 troll12_0124356_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356;do
    for k in a h p d;do args+=("two75${k}_${o}_8_0");done
done
VERIFY=1 RAND=751219 timeout -k2 63 /workspace/scope/rd46 1 1 0 "${args[@]}"
VERIFY=1 DIRECT=1 RAND=752191 timeout -k2 54 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124356_8_0 lp69a7_0124356_8_0 two75a_0124356_8_0 two75h_0124356_8_0 two75p_0124356_8_0 two75d_0124356_8_0
```

All following CUDA event measurements are for two ordinary hidden products
only. No worker or host CPU accounting. Median TOPS and range over median
for spread, change against pairfour using the mean paired sums ratio minus
one, SE in percentage points. The existing controls troll12, cr62a2 and
lp69a7 correspond to the earlier sliding buffer, overlap of read return
and overlap of writer release.

`RAND=759218 timeout -k3 71 /workspace/scope/rd46 18 16 0 pairfour_4012356_8_0 troll12_4012356_8_0 cr62a2_4012356_8_0 lp69a7_4012356_8_0 two75a_4012356_8_0 two75h_4012356_8_0 two75p_4012356_8_0 two75d_4012356_8_0`

185 samples, 960.0 MHz, 308.83 W, 56 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| lp69a7_4012356_8_0 | 993.33 | 59.46 | 5.13 | +0.383 | 0.261 |
| cr62a2_4012356_8_0 | 986.95 | 59.08 | 3.98 | +0.302 | 0.162 |
| pairfour_4012356_8_0 | 982.88 | 58.84 | 3.20 | +0.000 | 0.000 |
| troll12_4012356_8_0 | 978.37 | 58.57 | 4.09 | -0.650 | 0.325 |
| two75h_4012356_8_0 | 962.03 | 57.59 | 3.24 | -2.488 | 0.185 |
| two75p_4012356_8_0 | 955.20 | 57.18 | 3.47 | -2.807 | 0.233 |
| two75d_4012356_8_0 | 952.96 | 57.05 | 4.79 | -2.955 | 0.372 |
| two75a_4012356_8_0 | 955.35 | 57.19 | 3.95 | -3.013 | 0.204 |

Check direct launches with the best variant h as well, given the earlier
[opening pair](embeddingrelease.md) result.

`DIRECT=1 RAND=759338 timeout -k3 77 /workspace/scope/rd46 40 22 0 pairfour_4012356_8_0 lp69a7_4012356_8_0 two75h_4012356_8_0`

201 samples, 960.0 MHz, 308.95 W, 57 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| lp69a7_4012356_8_0 | 997.53 | 59.71 | 3.00 | +0.282 | 0.262 |
| pairfour_4012356_8_0 | 991.52 | 59.35 | 3.78 | +0.000 | 0.000 |
| two75h_4012356_8_0 | 965.87 | 57.82 | 2.52 | -2.835 | 0.124 |

Revert both phases. Every version was slower by 2.488% or more than the
ordinary pair in the graph test. The additional 138 streamed rows could
not compensate for the changes in synchronization, startup, addressing and
weight assignment. The direct repeat cost 2.835%, SE 0.124 even for the
best version. Graph capture alone cannot explain this result. The current
delayed publication version lp69a7 remains ahead of all four.
