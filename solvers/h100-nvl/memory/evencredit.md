# Even-slot release in a full worker

## Before editing, 2026-12-18

The second independent result for bi2 in
[creditwarp.md](creditwarp.md) warrants
a further test. The expected benefit is
under a quarter percent across the whole
worker, since only two of the large
products change. Try it on just the
regular full products outside the feed
and projection paths. This leaves the
short and portable dispatches on the
existing implementation.

The third warpgroup already submits the
odd stage and waits for completion of the
even one before its first warp contributes
to barrier 6. Have that first warp wait for
all 96 threads and publish peer arrivals
instead of the one in group zero. The other
two warps make ordinary arrivals. This
can decouple the next issue from the
credit broadcast but the issuing lane
must still observe the correct empty
barrier parity. The odd credits retain
their current sender. Also test a version
that includes the first product. Its
last credit to the global ring stays
with the elected group zero lane as it
still observes the last transfer.

Use bi2 with a fresh seed on another
board first. Inspect for spills and
additional fences, and compare the
worker streams before any acceptance.

### Second NVL

Use the original-worker measurement, placement
and platform from [rawinput.md](rawinput.md).
The first comparison here uses one normal
product as in [bulkoutput.md](bulkoutput.md).
All hashes matched `1113dbb522c6d0f1` on this
set with CUDA 13.4.92, sm_90a and order 4012356.
There is no CPU accounting for this kernel
diagnostic.

`RAND=423367 timeout -k3 45 /workspace/scope/rd9 52 38 0 sx0_4012356_8_0 bi2_4012356_8_0`

139 samples, 1035.0 MHz, 307.83 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| bi2_4012356_8_0 | 1046.89 | 62.67 | 10.14 | +0.728 | 0.545 |
| sx0_4012356_8_0 | 1043.15 | 62.45 | 6.49 | +0.000 | 0.000 |

bi2 won 14 of 19 pairs, but the first pair
was +8.99% and the median was only +0.399%.
On two more data sets in bulkoutput.md the
estimates were −0.348%, SE 0.313 and +0.241%,
SE 0.257, so the apparent 0.728% advantage
is uncertain.

### Integrated workers

bl0 changes the two regular full layers only,
bl1 also includes the cooperative first product.
Both keep the original credit order for the
projection and on short grids. Control tg12
is the previous worker with the same four-row
placement check. For this development test,
all three workers used CUDA 13.4.92, CUTLASS
v3.9.2, zero idle and no AMX. With 13.4 the
ordinary 4 by 4 register counts were 155, 156
and 156 for tg12, bl0 and bl1. The cooperative
counts were 166, 166 and 167. There were no
spills or C751 warnings for either candidate
with 13.4 or 12.8.93.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "." -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v ../main.o ../amx.o tpow_solver.cu -L "$root/lib" -o "$tmp/bin134/$f"
REPS=4 UNITS=1267200 WARM=0 GATE=76 timeout -k2 88 python3 -u /workspace/mirror.py tg12 bl0 bl1
```

The driver gave all three workers a 512-unit
known-answer test. For each of four paired
comparisons it selected a new seed and first
index and rotated the initial order. A short
202,752-unit request on the control preceded
each pair. Then the driver timed each of the
three workers, selected a second seed and index,
and timed them in reverse order. All eight
requests per worker matched by entire output
and digest, 10,137,600 units per worker.
Change is relative total rate over all eight
calls. SE uses the four ratios of paired sums.

| Job | Worker | Calls | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max CPU | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q42full | tg12 | 8 | 1054.822 | 63.14 | 2.00 | 1080.0 | 307.65 | 54 | 0x4 | 0.0233 | +0.000 | 0.000 |
| q42full | bl0 | 8 | 1056.015 | 63.22 | 1.95 | 1080.0 | 307.68 | 54 | 0x4 | 0.0232 | -0.135 | 0.426 |
| q42full | bl1 | 8 | 1056.717 | 63.26 | 1.27 | 1095.0 | 307.46 | 54 | 0x4 | 0.0230 | +0.314 | 0.264 |

No confirmed worker improvement. The change
limited to the two regular layers lost 0.135%,
SE 0.426. Including the first product gave
+0.314%, SE 0.264. The latter is a candidate
for longer timing or testing the first layer
in isolation. Leave the established credit
order in place.

