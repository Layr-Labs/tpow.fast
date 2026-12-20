# Earlier consumption on the independent blocks in a worker

## Before changes, 2026-12-19 UTC

The two-row lead on [independent readers](opportunistic.md) beat the
rolling reference on a 310 W NVL with both graph and direct launches. Move
this to a full worker as a comparison against the same source with the
original middle pair. Restrict changes to full grids with cooperative
support, use the same release after the first pair of dot products as in
[releaseworker.md](releaseworker.md), and keep the older four-row regular
fallback. The change could improve the full worker by about 0.1 to 0.2%.
This is small enough that measurement variability could erase it. Also
check the effect of calling the recovery pass in every grid, compiler
changes, a forced failure at unit-test time and possible loss of overlap
at higher clock rates.

## Build and host checks

m83a is the new two-row lead. m83z adds a deliberate miss at visit 137 on
block 13 using otherwise identical source, only for checking. m128a83 is
the same source as m83a from the sandboxed build with CUDA 12.8.93. Other
m83 versions used CUDA 13.4.92 as in [releaseworker.md](releaseworker.md).
Both host tests passed, including digest 5a64d5d887b4cd86cb3a843c63c36de3.
Matched addresses, communication masks, waiting keys, offsets, tile order
and every possible retry suffix against the standalone op81a model.

```
for l in a z; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/m83$l" tests/vectors/tpow-v1.json 2
done
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/m83a" sm_90a "$tmp/bin134/m128a83"
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check83.cpp -o check83 && ./check83
positions 1067360 stages 6209280 retry tiles 421360 OK
```

All three workers retained 34 of the 36 preceding kernel instruction
sequences. Replaced the two for the main and side pass and added the retry
kernel. Cooperative main, side and retry used 161, 166 and 156 registers
with 13.4.92 or 160, 166 and 156 registers with 12.8.93. No local loads,
stores or suspected poll conflicts in any of the nine encoded kernels.

## Device and controls

H100 NVL at the default 310 W, driver 595.112.13, EPYC 9654. No clock or
power adjustments. Unmodified fdb2f20 built for sm_90a using CUDA 13.4.92,
all KATs passing. Two rates were 993.052 and 998.988 TOPS, median 996.020,
59.62% of nominal, spread 0.596%, 975 MHz, 308.51 W, 47 C maximum, mask
0x4, maximum 0.0099 cores. The kernel tests of [side row
reuse](rowoverflow.md) ran on this same allocation.

Use the original ready43 executable, and the two builds of
[releaseworker.md](releaseworker.md) as controls. The m128 names and
ready43 use CUDA 12.8.93. Other m names use 13.4.92. All record elapsed
device and host work in a development mirror outside the ranked service.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 223 python3 -u /workspace/scope/bounds35.py ready43 m128a70 m128a83 m70a m83a m83z
RAYON_NUM_THREADS=5 ./ref35 <q83bounds.samples
```

All six workers passed the 512-unit known answers and matched on 53 calls
over 47 seeds. Each returned 7939172 units including nine calls ending at
the upper limit. The Rust reference matched all 192 sampled units across
31 seeds. Here are the single full-length replays from that check. No
temperature, frequency, power or spread measurement for those individual
calls. The z build always replays at least 94 steps of the independent
pass. It is included to check the recovery path, not as a performance
candidate.

| Worker | TOPS | Peak % | CPU |
|---|---:|---:|---:|
| ready43 | 994.517 | 59.53 | 0.0099 |
| m128a70 | 1005.179 | 60.17 | 0.0100 |
| m128a83 | 1004.561 | 60.14 | 0.0100 |
| m70a | 1000.830 | 59.91 | 0.0099 |
| m83a | 1002.845 | 60.03 | 0.0089 |
| m83z | 955.632 | 57.21 | 0.0095 |

## Stock local-gpu profiles

Both builds passed all 512 public conformance answers, plus 1032 audits
with zero failures each. Used the unmodified local-gpu profile and the
development host's no-sandbox option. These short trials are independent
of the longer paired runs. Percentages use 1670.5 dense TOPS as the
reference. q83certb is m128a83 and q83certa is m83a.

```
cd /workspace/scope
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH
export TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/m128a83 --out-dir "/tmp/tpow-jobs/q83certb/local-gpu" --note 'Check early middle-layer reads with independent recovery'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/m83a --out-dir "/tmp/tpow-jobs/q83certa/local-gpu" --note 'Check early middle-layer reads with independent recovery'
```

| Check | TOPS | Peak % | Spread % | MHz | W | Max C | CPU | Audits | Mask |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| q83certb | 1097.697 | 65.71 | 0.155 | 1463.75 | 199.46 | 56.0 | 0.0194 | 1032 | 0x4 |
| q83certa | 1105.394 | 66.17 | 0.164 | 1463.75 | 201.17 | 53.0 | 0.0195 | 1032 | 0x4 |

## Full worker comparison

Rotating forward and reverse order for eight pairs of two different
trials. Compared the exact [submitted worker](startup.md), the [earlier
ring](releaseworker.md) and this change, on the same input for each worker
in a trial. The seeds, unit ranges and digest streams matched. The
reference in the first table is ready43. Changes are averages of ratios of
paired sums. SE is in percentage points. Neither the timing tool nor the
worker requested a clock or power limit.

```
REPS=8 UNITS=1013760 WARM=0 GATE=78 timeout -k2 286 python3 -u /workspace/mirror.py ready43 m128a70 m128a83 m70a m83a
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q83time | ready43 | 16 | 995.739 | 59.61 | 2.114 | 975.00 | 308.78 | 59 | 0x4 | 0.0137 | +0.000 | 0.000 | 0/8 |
| q83time | m128a70 | 16 | 1003.708 | 60.08 | 2.138 | 990.00 | 308.79 | 59 | 0x4 | 0.0138 | +0.723 | 0.068 | 8/8 |
| q83time | m128a83 | 16 | 1004.520 | 60.13 | 2.310 | 990.00 | 309.05 | 59 | 0x4 | 0.0138 | +0.812 | 0.144 | 8/8 |
| q83time | m70a | 16 | 1001.637 | 59.96 | 2.160 | 990.00 | 308.95 | 59 | 0x4 | 0.0138 | +0.634 | 0.121 | 8/8 |
| q83time | m83a | 16 | 1004.466 | 60.13 | 1.768 | 990.00 | 309.07 | 59 | 0x4 | 0.0139 | +0.911 | 0.159 | 8/8 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q83time | m128a83 | m128a70 | +0.089 | 0.147 | 6/8 | -0.732 | +0.428 |
| q83time | m83a | m70a | +0.275 | 0.109 | 6/8 | -0.148 | +0.816 |
| q83time | m128a83 | ready43 | +0.812 | 0.144 | 8/8 | +0.076 | +1.331 |
| q83time | m83a | ready43 | +0.911 | 0.159 | 8/8 | +0.541 | +1.932 |
| q83time | m128a83 | m83a | -0.097 | 0.142 | 4/8 | -0.716 | +0.364 |

The additional side publications gained about a quarter percent over the
previous CUDA 13.4.92 worker. On the 12.8.93 build the gain was smaller
than its uncertainty. Both versions ran ahead of the submitted binary in
all eight pairs. The gains do not yet cover the required margin on the
board, and it remains uncertain how well they transfer to a 350 W system.
Keep this experiment available for combining with another layer pair.
Check whether returning slots has an additional measurable effect before
considering it in the solver.
