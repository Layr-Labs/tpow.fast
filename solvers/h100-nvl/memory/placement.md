# Four-row clusters for the full worker

## Before changing the main hidden product, 2026-12-18

The early results with mx3_0124563_8_0 in panels.md
suggest two changes may help when used together. Assign
four rows of 192 by 256 output tiles to each 16-block
cluster. Choose which four clusters share the first
strips according to the new weight transfer measurement
in bundles.md. Use panel 16 for the first eight blocks
of the 1 by 2 launch, so the first read is the same
as in the main and 2 by 4 groups. Aligning the panels
may shorten the range over which readers of the same
activation depend on the cache.

Retain the buffered first product. Apply the new routing
to complete grids on nonportable clusters with the
original fallback available. No change to partial grids,
the digest path, the channel chains or the delay in
the published solver. Compare against both fdb2f20 and
the first product b273646b. If 0.6% per ordinary layer
holds, that would mean 0.3% on all products, rising to
0.45% with the final projection at the same gain. Include
a control that changes only the two ordinary layers.
Test a version using constant phases and one carrying
them in a launch parameter, as in the measurement.
All variants must pass the order and address model again
using the production code, then comparison of every digest.

## Coverage and full comparisons

Use the main launch configuration and sm_90a setup from
b273646b with a new template branch for full products
after the first. Each 4 by 4 group sends 48 KiB per
activation row tile using four 12 KiB slices. For
each row one block sends the first 12 KiB of the first
panel, one sends the second 12 KiB, and the two others
do the same on the following panel. Every block also
sends one 16 KiB weight slice to the four readers in
its column. Each reader sees 112 KiB plus any required
bias. An eight-block cluster splits the work in two
rows of four. It uses 32 KiB weight slices, one per
row, and the same four-way activation split.

* mq16 uses the layout chosen on disposable device data
  and panel fields of 8 and 0 in pairs of panels. This
  corresponds to a starting panel of 0 for groups 0
  through 3 and 16 for groups 4 through 7.
* ms16 keeps the choice of orders but fixes the panel
  fields at compile time. mf16 also fixes the order to
  0124563. This is only a comparison on this one board.
* mo16 changes the two ordinary layers. mh16 changes
  only the one with the final projection. Both select the
  order on the GPU and use the panel fields of mq16.
* mp16 forces the portable 2 by 4 main layout and uses
  the separate embedding path. It checks fallback behavior.

```sh
# Each directory contains one test's headers and source.
# The static assignment in mf16 is checked against its own
# fixed order for every input, including a different requested order.
for b in mq16 ms16 mf16 mo16 mh16 mp16
do
  opt=
  [ "$b" == mf16 ] && opt=-DFIXED_ORDER=0x3654210u
  g++ -std=c++17 -O3 -Wall -Wextra -I"$b" $opt placement.cpp -o placement && ./placement
done
# Per test, in the test directory
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "." -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v ../main.o ../amx.o tpow_solver.cu -L "$root/lib" -o "$tmp/bin134/$f"
```

All six variants passed the host model compiled against the
corresponding scheduling header. Each test included all 35
possible sets of three clusters, portable groups and 1 to 128
steps with and without the projection. The 584 cases per
build covered 5,572,608 output tiles, 89,161,728 transfer
stages and 35,756,032 readers. Checked no holes or duplicate
output, address ranges, panel sets, receiver masks, matching
source and receiver locations, byte counts, retained data and
the two bias slots. No ptxas C751 or spills. The main kernels
of mq16 used 155 and 157 registers.

GPU tests used a 310 W NVIDIA H100 NVL, AMD EPYC 9454,
driver 595.112.13 and CUDA 13.4.92. All timings here are
unofficial development runs of the worker protocol. As in
bundles.md, skip the initial idle on all workers. The first
control orig is fdb2f20 with ordinary CPU selection.
For paired comparisons disable the optional AMX suffix on
all workers, including the control origoff and the previously
submitted entryoff. Use fresh seeds, all emitted bytes and
the same input on all workers for each trial. Start one worker
at a time, wait for its READY and run the fixed 512-unit
known answer before starting the next. The order selection
in the first worker should have exclusive use of the device
just as it does in a single-worker run.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 72 python3 -u /workspace/mirror.py orig
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' cmp7.py >cmp8.py
timeout -k3 80 python3 -u /workspace/scope/cmp8.py origoff entryoff mq16 ms16 mf16 mo16 mh16 mp16
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' /workspace/mirror.py >serial.py
REPS=5 UNITS=1267200 WARM=0 GATE=55 timeout -k2 258 python3 -u serial.py origoff entryoff mq16 ms16 mf16 mo16 mh16
```

The first control completed both requests. All eight workers
agreed on all 25 comparison requests, 1,270,952 units per
worker, including four ending at 2^59. All four active
selectors chose 0124563. The selected median transfer times
were between 0.1117 and 0.1123 ms and the runners-up between
0.1216 and 0.1279 ms. The same choice recurred at all four
starts for the longer paired test.

| Job | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max cores | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q10ctl | orig | 2 | 996.948 | 59.68 | 1.47 | 990.0 | 308.61 | 52 | 0x4 | 0.0067 | +0.000 | 0.000 |

The 258 second outer timeout ended q10timing after 68
of the 70 runs, with mo16 and mf16 remaining on the
last input. Observed cooling from a peak of 67 °C back
to the 55 °C gate between pairs. All completed results
agreed byte for byte. q10ss uses only the first four
complete forward and reverse pairs for all seven workers.
q10ssall uses all five pairs for the five workers with
complete results. For this and later tables, the change
is the ratio of summed rates to that of origoff minus
one, in percent. SE uses the mean differences of the
forward and reverse pairs, in percentage points.
The reported TOPS column is the median on each worker.

| Job | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max cores | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q10ss | origoff | 8 | 979.458 | 58.63 | 2.09 | 971.2 | 308.69 | 66 | 0x4 | 0.0107 | +0.000 | 0.000 |
| q10ss | entryoff | 8 | 979.417 | 58.63 | 2.58 | 975.0 | 308.44 | 67 | 0x4 | 0.0109 | +0.204 | 0.161 |
| q10ss | mq16 | 8 | 988.060 | 59.15 | 3.68 | 978.8 | 308.46 | 67 | 0x4 | 0.0109 | +0.873 | 0.263 |
| q10ss | ms16 | 8 | 990.844 | 59.31 | 3.67 | 975.0 | 308.37 | 67 | 0x4 | 0.0110 | +0.750 | 0.301 |
| q10ss | mf16 | 8 | 990.905 | 59.32 | 3.16 | 982.5 | 308.64 | 67 | 0x4 | 0.0109 | +0.821 | 0.202 |
| q10ss | mo16 | 8 | 985.602 | 59.00 | 2.82 | 982.5 | 308.58 | 67 | 0x4 | 0.0073 | +0.705 | 0.274 |
| q10ss | mh16 | 8 | 985.570 | 59.00 | 2.21 | 975.0 | 308.49 | 66 | 0x4 | 0.0109 | +0.613 | 0.275 |
| q10ssall | origoff | 10 | 978.045 | 58.55 | 2.10 | 971.2 | 308.69 | 66 | 0x4 | 0.0107 | +0.000 | 0.000 |
| q10ssall | entryoff | 10 | 982.704 | 58.83 | 2.57 | 975.0 | 308.44 | 67 | 0x4 | 0.0109 | +0.405 | 0.237 |
| q10ssall | mq16 | 10 | 986.145 | 59.03 | 3.68 | 975.0 | 308.49 | 67 | 0x4 | 0.0109 | +0.859 | 0.204 |
| q10ssall | ms16 | 10 | 986.931 | 59.08 | 3.69 | 975.0 | 308.40 | 67 | 0x4 | 0.0110 | +0.759 | 0.233 |
| q10ssall | mh16 | 10 | 985.570 | 59.00 | 2.44 | 975.0 | 308.52 | 67 | 0x4 | 0.0109 | +0.577 | 0.216 |

With all five pairs the leader by mean throughput was
mq16, +0.859% over origoff and about +0.45% beyond
entryoff. It was faster than origoff on eight of ten
inputs. The small differences between mq16 and ms16 do
not establish which is faster. Include both with the
two controls for 4,194,304-unit comparisons using the
same serial initialization.

```sh
REPS=4 UNITS=4194304 WARM=0 GATE=55 timeout -k2 348 python3 -u serial.py origoff entryoff mq16 ms16
```

Both selectors chose 0124563 again, with median times
of 0.1119 and 0.1121 ms versus 0.1236 and 0.1228 for
second place. The GPU warmed to 70 °C. With the time
from the thermal gate included, the remaining rental
period could not accommodate the fourth complete pair.
Stopped after the third pair and retained all six trials,
25,165,824 units per worker. Every output byte matched.

| Job | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max cores | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q10l | origoff | 6 | 966.172 | 57.84 | 2.16 | 937.5 | 308.92 | 69 | 0x4 | 0.0076 | +0.000 | 0.000 |
| q10l | entryoff | 6 | 971.941 | 58.18 | 1.99 | 952.5 | 308.68 | 70 | 0x4 | 0.0085 | +0.533 | 0.573 |
| q10l | mq16 | 6 | 978.916 | 58.60 | 1.22 | 975.0 | 308.70 | 70 | 0x4 | 0.0087 | +1.344 | 0.345 |
| q10l | ms16 | 6 | 973.418 | 58.27 | 1.59 | 960.0 | 308.60 | 69 | 0x4 | 0.0087 | +0.678 | 0.401 |

All three forward and reverse pairs favored mq16 over
origoff, by 0.821%, 1.996% and 1.222%. On individual
inputs mq16 led five times. Comparing the same pairs to
entryoff gave +0.165%, +0.524% and +1.743% with SE 0.477
percentage points. Prefer mq16 for further testing.
The measured change exceeds 1% on this set but the
uncertainty includes substantially less than 1%. It
does not establish the speed of a cooled worker on a
different 400 W device. A repeat on independent hardware
and official evaluation remain important.

