# Placement of the buffer in the worker

Prediction before editing on 2026-12-19, fdb2f20 and
[combinedpair.md](combinedpair.md). The second [projection
comparison](projectedpair.md) favored pairing layers 3 and 4 over pairing
2 and 3. If this survives changes in cache state and the complete
schedule, it could save 0.5 to 0.8% of full-worker time. Integrate both
prhead1 and prhead7 layouts in separate test builds. Use only two full
activation buffers. Read layer 2 output, write the compact layer 3 buffer
and use the exact same projection and partial-sum storage as the
independent final product. Hold the last activation stage through all
warpgroup reads. Do not separately clear the partials within the grid
because the original batch clear already covers them. Retain the original
path for short grids and fallback.

p56main retains the original activation sender map with 3+2 senders.
p56four splits both panels between two senders each. As before all 16
consumers of a row signal the return credit. The two build families each
use the same test boards and inputs within each comparison. p56128a and
p56128b are the corresponding 12.8.93 builds. Their controls are ready43
and m128f50 (the existing middle pair). The 13.4.92 controls are mctrl50
and mfixed50.

Build check commands

```sh
g++ -std=c++17 -O3 -Wall -Wextra -I "$x" check56.cpp -o check56-"$x"
./check56-"$x"
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/$x" sm_90a "$tmp/bin134/$out"
"$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I . -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v tpow_solver.cu ../amx.o ../main.o -o "$tmp/bin134/$x"
```

All four builds passed. For both headers the placement checker used the
exact schedule, including the final projection's transfer flags and
partial offsets, and passed all 35 layouts, 1182720 output tiles, 18923520
transfers and 5376000 peer checks with acyclic credit dependencies. Both
13.4 builds had zero spills and no C7519. `cuobjdump -res-usage` and
`cuobjdump -sass -fun "$sym"` on the cooperative kernel showed 158
registers, no stack or local memory, no local load or store and 40 integer
matrix instructions in all four builds. No uniform register overlap was
found by the limited [handoff.md](handoff.md) check on the six yields in
this kernel.

## First full-worker comparison

H100 NVL at the provider's 310 W limit, EPYC 9454 and 595.112.13.
Unmodified fdb2f20 first with `REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout
-k2 78 python3 -u /workspace/mirror.py orig`. Development measurements are
effective TOPS with fresh inputs using mirror.py. Every corresponding
digest buffer has to agree. Each timed input is unique and the order of
workers in every other call is reversed. The table shows median TOPS,
percent of 1670.5 peak, full spread as percent of median, median MHz and
W, maximum temperature, union of reason masks, maximum CPU cores, and mean
percent difference of two-call sums with standard error in percentage
points and positive pairs. The first worker in each job is its reference.

### Output checks

`REPLAY=1 timeout -k3 146 python3 -u /workspace/scope/bounds35.py ready43 m128f50 p56128a p56128b p56main p56four`

All six programs passed the 512-unit test on start and matched in every
byte on 53 cases, 7939172 units per worker from 47 seeds. Nine requests
ended exactly at the unit limit. The final replay of 4194304 units gave
buffer SHA-256
9aaaf6916d7af09325c877df42a5002cc2120a683f4b505376930c43181c3dd3 in every
worker.

### Profiling

`timeout -k3 35 nsys profile --cuda-graph-trace=node --sample=none --cpuctxsw=none --trace=cuda --export=sqlite --force-overwrite=true -o "$f" /workspace/bin/"$f" <request > "$f.raw" 2> "$f.stderr"`

Nsight Systems 2025.1.1 captured 304128 units for each worker. All digests
agreed. The following lines show first-product launch count including
initialization, names in grid order, graph executions of the last main
kernel in timed grids, median ms for all kernels from the start of
feed_first to the last product's completion, then median ms of each
112-block launch. The final field for paired workers gives the median time
the concurrent twenty side blocks finished ahead of the paired main grid.

```
ready43 25 feed_first hidden hidden hidden 23 24.6816 6.5688 5.995 5.9907 6.1226
m128f50 25 feed_first ends together ends hidden 23 24.7982 6.4797 1.4894 9.5985 1.1651 6.0398 0.3617
p56128a 25 feed_first hidden ends together ends 23 24.9929 6.4792 5.9051 1.4886 9.9027 1.1917 0.4501
p56128b 25 feed_first hidden ends together ends 23 25.0008 6.4752 5.9046 1.4885 9.9152 1.1923 0.4601
p56main 25 feed_first hidden ends together ends 23 24.9226 6.4792 5.9007 1.4825 9.8366 1.1899 0.4012
p56four 25 feed_first hidden ends together ends 23 25.274 6.563 5.9859 1.5033 9.9776 1.2063 0.4153
```

All paired versions ran one direct full grid and 23 graph grids in the
timed request. The central projected section took about 0.3 ms more than
the earlier middle pair and left its twenty independent blocks idle for
0.4 to 0.46 ms at the end. Separate timings are needed for the score
comparison. These traces include changing device clocks and capture
overhead.

### Complete timing runs

The sample comparison with `RAYON_NUM_THREADS=5 ./ref35
<q56bounds.samples` agreed on all 192 unique units over 31 seeds. The unit
counts in the following commands are development overrides.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
REPS=4 UNITS=1013760 WARM=0 GATE=78 timeout -k2 125 python3 -u /workspace/mirror.py mctrl50 mfixed50 p56main p56four
REPS=4 UNITS=1013760 WARM=0 GATE=78 timeout -k2 125 python3 -u /workspace/mirror.py ready43 m128f50 p56128a p56128b
```

| Job | Worker | Calls | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Cores | Delta % | SE | Won |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| q56ctl | orig | 2 | 1003.671 | 60.08 | 0.068 | 1005.00 | 308.28 | 53 | 0x4 | 0.0066 | +0.000 | 0.000 | 0/1 |
| q56c13 | mctrl50 | 8 | 1012.412 | 60.61 | 2.253 | 1035.00 | 307.79 | 69 | 0x4 | 0.0139 | +0.000 | 0.000 | 0/4 |
| q56c13 | mfixed50 | 8 | 1020.069 | 61.06 | 1.437 | 1065.00 | 307.86 | 69 | 0x4 | 0.0094 | +0.743 | 0.300 | 4/4 |
| q56c13 | p56main | 8 | 1016.862 | 60.87 | 1.667 | 1072.50 | 307.73 | 69 | 0x4 | 0.0094 | +0.831 | 0.384 | 4/4 |
| q56c13 | p56four | 8 | 1017.948 | 60.94 | 1.783 | 1068.75 | 307.73 | 69 | 0x4 | 0.0094 | +0.733 | 0.413 | 4/4 |
| q56c12 | ready43 | 8 | 999.506 | 59.83 | 1.133 | 1020.00 | 307.83 | 71 | 0x4 | 0.0092 | +0.000 | 0.000 | 0/4 |
| q56c12 | m128f50 | 8 | 1004.179 | 60.11 | 0.909 | 1035.00 | 307.65 | 72 | 0x4 | 0.0092 | +0.528 | 0.177 | 4/4 |
| q56c12 | p56128a | 8 | 1006.276 | 60.24 | 0.916 | 1057.50 | 307.59 | 71 | 0x4 | 0.0092 | +0.585 | 0.203 | 4/4 |
| q56c12 | p56128b | 8 | 1005.545 | 60.19 | 1.038 | 1050.00 | 307.69 | 71 | 0x4 | 0.0092 | +0.488 | 0.155 | 4/4 |

Against the middle pair alone, the five-sender version had a mean gain of
0.087%, SE 0.136, on CUDA 13.4.92, and 0.057%, SE 0.115, on 12.8.93. The
four-sender version trailed by 0.011% and 0.040%, with SE 0.116 and 0.085
respectively. Repeat the first 13.4 comparison directly between the two
best placements.

```
REPS=4 UNITS=709632 WARM=0 GATE=78 timeout -k2 41 python3 -u /workspace/mirror.py mfixed50 p56main
```

| Job | Worker | Calls | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Cores | Delta % | SE | Won |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| q56extra | mfixed50 | 8 | 1015.200 | 60.77 | 1.614 | 1065.00 | 307.76 | 68 | 0x4 | 0.0133 | +0.000 | 0.000 | 0/4 |
| q56extra | p56main | 8 | 1019.221 | 61.01 | 1.684 | 1072.50 | 307.44 | 68 | 0x4 | 0.0132 | +0.190 | 0.337 | 2/4 |

### Harness check

The full local-gpu profile used the stock Rust harness with no CLI
overrides. Each worker passed 512 conformance checks and 1032 audits
including the warmup. The archived run.json score, score.json and
executable SHA-256 were checked. The CPU and GPU samples below are for
three short measured trials of 262144 units each. These are unofficial and
do not estimate the ranked result.

```
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p56128a --out-dir "$out" --note 'Check exact projection from two paired final grid products'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p56128b --out-dir "$out" --note 'Check exact projection from two paired final grid products'
```

| Worker | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Cores |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| p56128a | 1089.242 | 65.20 | 0.408 | 1480.00 | 199.15 | 66 | 0x4 | 0.0193 |
| p56128b | 1088.196 | 65.14 | 0.165 | 1497.50 | 203.92 | 69 | 0x4 | 0.0192 |

Inconclusive relative to the existing pair. The extra comparison put
p56main ahead in two pairs and behind in two. All tested final-pair
workers are bit-exact on the measured cases, but no version reliably beats
the existing worker. Keep the middle pair in the repository. The visible
lag between the two launches finishing is worth another experiment with
side coverage.
