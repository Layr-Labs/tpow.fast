# Complete worker with a sliding middle pair

## Plan before changes, 2026-12-19 UTC

The arithmetic and weight order stay the same as
[the current worker](startup.md). On a full grid
use the two-prefill, four-extra-column winner of
[the paired measurements](rollingcolumns.md)
for products 2 and 3. It won seven of seven
pairs on that development board, averaging
1.407%. Two of four hidden products makes
roughly 0.65% a plausible whole-worker target
if the gain survives the differing thermal and
launch conditions. Record the gain against
the unmodified immediate-start worker at the
same clock policy and without launch delays.

Share the existing product loop, offset compensation,
swizzle and SMEM release helpers. Keep both
logical weight and bias pointers independent
as each layer has a separate allocation. Use
the high end of S.act[0] for the counters once
the first product is complete. End launches
make only 264 and consume 206 full tile rows,
and the cooperative part can only write
intermediate activations below row tile 470.

Products 2 and 3 share S.act[1] for the old
input and final output. Prefix, side and
deferred reads finish before the corresponding
second-product writes. For a live row, before
the first consumer TMA, each reader acquires
all 48 warpgroup publications for that row.
Those publications follow completion of every
first-product input transfer from that row.
There are no later reads of those bytes by
product 2. Intermediates are held in the
separate S.act[0] array, with the same early
credit and normal cluster release checks as
in the paired test. Use the existing path for
partial grids, portable clusters and unsupported
layouts. Validate the worker with direct
launches as well as captured grids.

The first integrated build mfull50 passed the
35-layout address and ownership check including
1,182,720 tiles, 18,923,520 stages and 5,376,000
peer checks. CUDA 13.4.92 reported 157 registers
and no spills or C7519, but also a 512-byte
stack frame for middle::together. Disassembly
has 64 LDL and 69 STL instructions. The
range-based reset of the 128 accumulator
offsets generated a loop storing to the stack.
Avoid this build. Try the explicit indices
of the microbenchmark and the ordinary
overlapped reset separately. Predict removal
of 384 KiB per block per step of local traffic
and a return to the 0.65% target. Recheck
the register report and disassembly.

mfixed50 uses explicit indexed initialization
after the epilogue. mreset50 uses the original
integrated epilogue on the same layout.
Each required 160 registers per thread, zero
spill and no local frame. Both disassemblies
showed 32 static IGMMA, 16 STG and no LDL
or STL in middle::together. The mctrl50
comparison uses the starting worker built by
the same toolchain. The additional build
mnog50 uses the mfixed50 source with
`-DTPOW_GRID_GRAPHS=0` and a temporary
diagnostic that logs enabled launches and
fails the test if the pair is disabled. None
of the diagnostic changes are needed in the
worker. CUDA 13.4.92, sm_90a, existing main
and AMX objects from the same sources.

```
g++ -std=c++17 -O3 -Wall -Wextra -I "$src" check50.cpp -o check50
./check50
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I . -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v tpow_solver.cu ../amx.o ../main.o -o "$tmp/bin134/$name"
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/mfixed50" sm_90a "$tmp/bin134/m128f50"
```

The last command uses CUDA 12.8 in the local
bwrap and seccomp build with the same solver
source as mfixed50. It produced SHA-256
dca85b27b9fc2e83be6359638fc9de3f17a5b4f12dd82439437bc30ac5242116.
Its cooperative middle kernel used 161 registers
and no stack or local memory. No C7519.
Inspect the image with `cuobjdump -res-usage`
and `cuobjdump -sass -fun "$f"` for the
middle::together symbol.

## First worker tests, CUDA 12.8

The available H100 NVL had driver 570.195.03,
310 W and an AMD EPYC 9454 host. Repeat the same
sandbox build for mreset50 as m128r50 and for
the direct test as m128n50. The control ready43
is the archived immediate-start release. The
original fdb2f20 worker first passed the KAT.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 70 python3 -u /workspace/mirror.py orig
/workspace/scope/weights8 10 6 508721 1 48
REPLAY=1 timeout -k3 151 python3 -u /workspace/scope/bounds35.py ready43 m128f50 m128r50 m128n50
./ref35 < q50bounds.samples
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/m128f50 --out-dir "$out" --note 'Check an in-place sliding pair for middle products in full grids'
```

The original control measured 1,038.98 and
1,008.03 TOPS. Median 1,023.50, spread 3.023%.
1,005 MHz, 308.67 W, maximum 77 °C, cap mask 0x4
and at most 0.008 CPU cores. Placement 0145236
won all ten layout probes. All four workers
agreed on all 53 cases and 7,939,172 units
each with 47 distinct seeds and nine cases
ending at 2^59. The Rust Model comparison
verified all 192 unique selected samples from
31 seeds. The direct build reported both first
and middle products enabled and graph use off.
The long boundary check hit 85 °C and hardware
throttling, so discard that check's timings.

The unmodified Rust harness ran the local-gpu
profile without overrides on m128f50, worker
SHA verified against run.json. It passed 512
conformance units and all 1,032 audits on one
warmup and three measured trials of 262,144
units each. Times were 0.505523, 0.507892,
0.513315 and 0.506685 seconds. Measured median
1,114.900 TOPS, spread 1.295%, median 1,465 MHz
and 200.71 W, peak 68 °C, mask 0x4 and maximum
0.01974 CPU cores per score.json. Including
warmup, temperature peaked at 70 °C and CPU
usage at 0.01978 cores. Time to READY ranged
from 0.356 to 0.371 s. These short trials are
unofficial and the warmup and audit intervals
prevent interpreting the telemetry as sustained.

## Trace and sanitizer

`nsys profile --cuda-graph-trace=node --sample=none --cpuctxsw=none --trace=cuda --export=sqlite --force-overwrite=true -o "$f" /workspace/bin/"$f" <request`
used the same new seed and first unit in a
304,128-unit run of ready43, m128f50 and
m128r50. All output bytes agreed. Nsight
Systems 2025.1.1 captured 24 grid calls after
initialization. Each candidate issued one
direct cooperative middle launch followed by
23 through graphs. Initialization also ran
one graph. In m128f50 the medians for the
first, paired and final portions were 6.451,
12.139 and 6.015 ms, with a median 24.604 ms
between the first product's start and completion
of the projection. The paired portion split
into 1.500, 9.481 and 1.158 ms, with the
concurrent side finishing 285 us before the
cooperative part. The equivalent middle portion
took 12.152 ms in ready43 and 12.168 ms in
m128r50. Clocks changed during capture and
the stages are reported separately for
diagnostics only.

`compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --target-processes all --error-exitcode 55 python3 -u call.py`
launched the worker as a child and compared its
stdout with ready43 run without instrumentation.
On this version of Compute Sanitizer (2025.1.0,
build 35583870), ready43, m128f50 and m128r50
all exited on signal 11 before READY. The
earlier two direct shell invocations and the
attempt with `--kernel-name kns=middle` also
failed before READY. Do not count these as
passes even though the summary said zero
reported device errors. m128n50 with direct
launches passed with zero errors on 12,672
units, then on 12,672, 12,673 and 50,688 units
ending at 2^59. The three response bodies
plus READY matched all 1,216,542 bytes.

## Worker comparison

`REPS=4 UNITS=1013760 WARM=0 GATE=55 timeout -k2 122 python3 -u /workspace/mirror.py ready43 m128f50 m128r50`

Each repetition rotates the order, then
reverses it with a new seed and offset. The
122 s job limit allowed three complete pairs
with a 55 °C start gate between pairs. Discard
the single observation in repetition four.
All three workers returned identical digests
in all six complete calls. Relative changes
are ratios of total times within each pair
averaged across the three pairs, with standard
errors in percentage points.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max CPU | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| ready43 | 994.68 | 59.54 | 7.583 | 975 | 308.75 | 83 | 0x4 | 0.0095 | 0 | 0 |
| m128f50 | 998.80 | 59.79 | 6.995 | 1005 | 308.61 | 83 | 0x4 | 0.0136 | +0.107 | 0.285 |
| m128r50 | 994.73 | 59.55 | 6.177 | 982.5 | 308.56 | 83 | 0x4 | 0.0094 | -0.069 | 0.287 |

This is inconclusive. The short comparison
cannot resolve a gain of this size on a card
with this degree of temperature drift. Repeat
on a different card before deciding.

## Second worker test, CUDA 13.4.92

On the second NVL (310 W, driver 595.112.13,
EPYC 9454 host), the untouched control KAT
and two full-size trials ran with
`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`.
Rates were 1,007.825 and 1,007.705 TOPS,
median 1,007.765, spread 0.012%, 1,005 MHz,
308.34 W and peak 52 °C. The mask was 0x4
and the CPU peak 0.0067 cores.
`/workspace/scope/weights8 10 6 535612 1 48`
picked 0124563 in ten of ten repeats.

`REPLAY=0 timeout -k3 151 python3 -u /workspace/scope/bounds35.py mctrl50 mfixed50 mreset50 mnog50 m128f50`
checked five builds on the same 52 fresh
cases, 3,744,868 units per build, 46 distinct
seeds and nine inputs ending at the maximum
index. All output bytes agreed. On this host
Compute Sanitizer was still 2025.1.0.0. The
three upper-bound calls of 12,672, 12,673
and 50,688 units agreed under memcheck with
mnog50. The two graph builds exited on signal
11 under the checker before READY, as on
the older driver. The following comparisons
use normal execution.

Rust verified all 174 distinct selected units
over 30 seeds using `./ref35 <q53bounds.samples`.
The original baseline ran at 60.33% of peak.
The first board's original baseline was
61.27%, and the 1,114.900 TOPS local-gpu check
was 66.74% of 1,670.5.

`REPS=6 UNITS=1013760 WARM=0 GATE=74 timeout -k2 124 python3 -u /workspace/mirror.py mctrl50 mfixed50 mreset50`

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max CPU | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| mctrl50 | 1015.146 | 60.77 | 1.612 | 1027.5 | 307.68 | 69.0 | 0x4 | 0.0093 | 0.0 | 0.0 |
| mfixed50 | 1018.529 | 60.97 | 1.848 | 1065.0 | 307.69 | 69.0 | 0x4 | 0.0094 | 0.396 | 0.116 |
| mreset50 | 1020.99 | 61.12 | 2.445 | 1057.5 | 307.68 | 69.0 | 0x4 | 0.0094 | 0.347 | 0.164 |

On identical data mfixed50 finished sooner
than mctrl50 in 11 of 12 calls, or five
of six forward and reverse pairs. Pair
differences were +0.531, +0.139, +0.620,
+0.611, -0.056 and +0.533 percent. mreset50
won eight calls or four pairs. No thermal
limit flag appeared during these comparisons.

## Cross-compiler check on the second card

`REPS=4 UNITS=709632 WARM=0 GATE=76 timeout -k2 85 python3 -u /workspace/mirror.py ready43 m128f50 mctrl50 mfixed50`

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max CPU | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| ready43 | 992.94 | 59.44 | 2.109 | 1005.0 | 307.78 | 72.0 | 0x4 | 0.013 | 0.0 | 0.0 |
| m128f50 | 1000.149 | 59.87 | 2.121 | 1035.0 | 307.92 | 73.0 | 0x4 | 0.0065 | 0.995 | 0.553 |
| mctrl50 | 992.882 | 59.44 | 1.678 | 1001.25 | 307.91 | 72.0 | 0x4 | 0.0065 | 0.186 | 0.128 |
| mfixed50 | 1001.115 | 59.93 | 1.794 | 1031.25 | 307.95 | 72.0 | 0x4 | 0.0131 | 0.844 | 0.466 |

The second check used 709,632 units per
call with matching outputs across the four
workers. Versus the matching starting workers,
the sliding pair gained 0.995%, SE 0.553 with
CUDA 12.8 and 0.658%, SE 0.454 with 13.4.92.
The latter used mctrl50 as its within-build
control. All four forward and reverse pairs
were included. A separate diagnostic with
`--check-warpgroup-mma no` did not clear
the pre-READY sanitizer problem in mctrl50,
mfixed50 or mreset50.

Keep the explicit indexed reset and the
sliding pair for full grids on devices that
can admit seven cooperative clusters. It won
the longer full-worker test, improved on the
same control in two shorter comparisons and
retained the original paths for unsupported
configurations. These are development results.
The repeated evidence does not establish a
gain large enough for promotion.
