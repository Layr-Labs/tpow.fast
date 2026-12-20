# Isolating the first product in complete workers

## Hypothesis before editing, 2026-12-18

The separate embedding before the four-row product
showed a 3.535% advantage on individual launches
and a 1.196% loss on long blocks of launches in
[independent.md](independent.md). The reference
there was the first product in the worker tg12.
A real request always alternates one such product
with three other operations. Compare their complete
worker rates. The previous estimates correspond to
a possible range from a loss of 0.3% to a gain of
0.9%. Keep the layout selection on each full grid
and the 35-way search intact. Force use of the
unchanged separate embedding path only after the
search for gs35. This choice also puts all four
hidden products on the same captured launch path.
Use the same enclosing driver and development flags,
with the initial 175-second delay and the optional
CPU work disabled for timing. Compare all bytes.

## Comparing complete workers, 2026-12-18

Development H100 NVL at the default 310 W, driver
595.112.07, Xeon Platinum 8452Y. CUDA 13.4.92,
CUTLASS 3.9.2, SM90a. Start from the four-row
worker in [validation.md](validation.md).
Use the same shorter startup for tg12, gs35 and
gv35. The gs35 version changes only the choice
of embedding after initialization, with
`S.use_feed=false;` just after choose_strips.
For gv35, retain the input pipeline, try the optional
VNNI supplement in [signedvector.md](signedvector.md)
and suppress AMX to exercise it on this host.
Use the same VNNI feature and startup digest checks
as on a non-AMX host. Stock orig is fdb2f20 with
the initial wait removed. Stock origoff also
disables AMX, as do tg12 and gs35.

```
g++ -std=c++17 -O3 -Wall -pthread -c amx.cpp -o amx35.o
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I . -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v ../main.o "$amxfile" tpow_solver.cu -L "$root/lib" -o "$tmp/bin134/$f"
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 134 python3 -u /workspace/scope/bounds35.py origoff tg12 gs35 gv35
REPS=4 UNITS=4194304 WARM=0 GATE=78 timeout -k2 259 python3 -u /workspace/mirror.py tg12 gs35 gv35
```

Use amx35.o for gv35 and ../amx.o for the other
binaries. No spills and no C751 warnings for
either new build. The protocol is the same as
[validation.md](validation.md). Here the shorter
boundary list is

```
1 7 31 32 33 96 98 99 100 396 511 512 513 791 792 793 8191
8192 8193 12544 12671 12672 12673 25343 25344 25345 38015
38016 38017 50687 50688 50689 101375 101376 101377 202751
202752 202753 202799 202850 202981 215424 253439 253440
253441 254001 267879
```

Follow it with repeated use of the same model seed
at (1<<59)-202753 for 12679, 25345, 50689, 202753,
12679 units and the previous 4,194,304-unit failure
case. The four workers matched all output bytes on
53 cases and 7,939,172 units each using 47 distinct
seeds. Nine requests ended at the exclusive unit
limit. They passed the 512-unit initial vector
check. The large replay returned SHA-256
`9aaaf6916d7af09325c877df42a5002cc2120a683f4b505376930c43181c3dd3`.
A separate Rust program linked against the crate
with `rustc --edition 2021 -O -L dependency=target/release/deps --extern tpow=$(echo target/release/deps/libtpow-*.rlib) ref35.rs -o ref35`
and run with `RAYON_NUM_THREADS=5 ./ref35 <q35bounds.samples`
grouped the samples by seed, generated Model
objects and called unit_digests. It matched all
192 distinct samples across 31 seeds, including
the ends of the intervals assigned to the CPU.

For timing, issue one short primer before each
pair of triplets. Use fresh starts and seeds for
each triplet. Reverse worker order in the second
triplet and rotate the starting worker between
pairs. Compare all bytes for each matched triplet.
The development temperature threshold only controls
waiting in the external test program. It does not
change any device setting. Measure wall time through
the final output byte, CPU from process ticks
and GPU samples from nvidia-smi at 200 ms. Each
table shows median throughput, fraction of 1670.5,
range over median, median clock and power, peak
temperature, union of throttle reasons and maximum
CPU cores. The last two columns give the paired
percentage change and its standard error in
percentage points versus the first row in each job.

The last two columns aggregate by the four pairs
of successive triplets, using the ratio of summed
rates for the overall comparison and the distribution
of the four paired ratios for SE.

| Job | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | °C max | Mask | CPU max | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q35ctl | orig | 2 | 1028.847 | 61.59 | 0.42 | 1046.2 | 307.66 | 46 | 0x4 | 1.7411 | +0.000 | 0.000 |
| q35full | tg12 | 8 | 1034.182 | 61.91 | 0.74 | 1061.2 | 307.85 | 59 | 0x4 | 0.0115 | +0.000 | 0.000 |
| q35full | gs35 | 8 | 1029.343 | 61.62 | 0.76 | 1035.0 | 307.89 | 58 | 0x4 | 0.0102 | -0.446 | 0.057 |
| q35full | gv35 | 8 | 1033.353 | 61.86 | 0.54 | 1061.2 | 307.81 | 58 | 0x4 | 1.7359 | -0.141 | 0.072 |

All 24 timed runs agreed with their peers. Looking at
the eight triplets individually, gs35 lost all eight
comparisons. It averaged 0.4460% behind tg12 with
SE 0.0552 percentage points, an additional 39.23 ms
per request. gv35 won once. It averaged 0.1408%
behind with SE 0.0549, an additional 12.35 ms. This
excludes the delay before READY, which was disabled.
For both, the largest observed differences in the
eight comparisons were losses.

**Revert both.** Keep the cooperative first product.
No gain for the VNNI supplement here. Its small CPU
contribution needs to outweigh any new scheduling
costs and the competing CPU activity. These are
development results on a 310 W machine. There was
no slowdown signal from CPU accounting exceeding the
two-core bound, and the original AMX path was active
only on the separate stock control.

