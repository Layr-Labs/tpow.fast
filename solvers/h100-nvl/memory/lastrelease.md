# Projecting the extra reader in the complete worker

## Before changes, 2026-12-19 UTC

The fourth producer in the [middle pair worker](sideworker.md) added about
0.1 to 0.3% over the rolling version on a 310 W NVL. Try the corresponding
[end pair](sideprojection.md), subject to both correctness and the kernel
screen. Apply this to layers 3 and 4 and compare with the rolling
[projection worker](projectionworker.md) and with ready43 on the same
board. These choices overlap on layer 3 so only one of the pairs can be
active. A gain of 0.2 to 0.4% over that rolling worker would also be
useful if it can be combined with a change to the opening pair. Use
separate projection accumulators throughout and clear the whole affected
portion before retry. The ordinary first-layer path and the partial-grid
fallback should be unchanged.

## Host verification

Versions p86a and p86h use a two-row lead. The former publishes with a
release per warpgroup, the latter with one per block. In p86z also force
block 13 to miss the 138th visit to require replay even in the absence of
normal scheduling delays. For tests only. Use CUDA 13.4.92 as in
[projectionworker.md](projectionworker.md), and also the CUDA 12.8.93
build below. The host tests passed for all three variants, including unit
1 digest 5a64d5d887b4cd86cb3a843c63c36de3. Matched the [standalone
model](sideprojection.md) for all 1067360 positions, 6209280 stages and
421360 possible retry tiles.

```
for l in a h z; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/p86$l" tests/vectors/tpow-v1.json 2
    g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check86$l.cpp -o check86$l && ./check86$l
done
for l in a h; do
    TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/p86$l" sm_90a "$tmp/bin134/p128${l}86"
done
```

All five workers retained 37 of the preceding 39 encoded kernels. The main
and side kernels changed, and the clear and retry kernels were new. Main,
side, clear and retry used 157, 159, 10 and 154 registers per thread
respectively with both compilers. No local memory or suspected poll
conflicts in the main, side and retry kernels.

## Baseline and comparison

H100 NVL at the default 310 W, driver 595.112.13, EPYC 9654. Unmodified
fdb2f20 with CUDA 13.4.92, all KATs passing. Two development trials were
1031.611 and 1028.327 TOPS, median 1029.969 and 61.66% of nominal. Spread
0.319%, 1035 MHz, 307.95 W, 46 °C maximum, mask 0x4, maximum 0.0091 CPU
cores. No clock or power adjustments. Same allocation as
[sideprojection.md](sideprojection.md) and
[sideopening.md](sideopening.md).

For correctness, compare against the original ready43 binary. Include both
builds of the [independent readers for the central pair](sideworker.md),
and h from [projectionworker.md](projectionworker.md). CUDA 12.8.93 for
ready43, m128 and p128, 13.4.92 otherwise. Use a separate CPU reference on
192 positions sampled across the test set. Preserve the final digest
stream at every trial size to compare the models.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 289 python3 -u /workspace/scope/bounds35.py ready43 m128a83 p128h73 p128a86 p128h86 m83a p73h p86a p86h p86z
RAYON_NUM_THREADS=5 ./ref35 <q86bounds.samples | tee q86bounds.rust
```

All ten known answer checks passed. All digest streams matched across 53
requests totaling 7939172 units per worker and 47 seeds, with nine
requests ending exactly at the upper limit. The Rust calculation matched
the 192 sampled positions across 31 seeds. The table shows the single
4194304-unit historical replay from those checks in the order tested. No
power, frequency, temperature or spread reading for a single call.
Reversing the execution order and timing additional pairs is important
here, as all four workers at the end of the sequence before z gave similar
rates. The z build deliberately replays at least 94 steps per full grid.

| Worker | TOPS | Peak % | CPU |
|---|---:|---:|---:|
| ready43 | 1026.137 | 61.43 | 0.0102 |
| m128a83 | 1035.672 | 62.00 | 0.0114 |
| p128h73 | 1033.835 | 61.89 | 0.0114 |
| p128a86 | 1049.998 | 62.86 | 0.0093 |
| p128h86 | 1048.887 | 62.79 | 0.0104 |
| m83a | 1047.810 | 62.72 | 0.0104 |
| p73h | 1046.754 | 62.66 | 0.0092 |
| p86a | 1048.706 | 62.78 | 0.0104 |
| p86h | 1047.900 | 62.73 | 0.0104 |
| p86z | 957.722 | 57.33 | 0.0106 |

## Full local-gpu checks

All four performance candidates passed 512 conformance checks and 1032
audits apiece, no failures. The same unmodified local-gpu profile and
development no-sandbox option as [sideworker.md](sideworker.md). These
short trials are independent of paired measurements. Letters a and h
correspond to p86a and p86h. Letters b and c correspond to p128a86 and
p128h86.

```
cd /workspace/scope
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p86a --out-dir "/tmp/tpow-jobs/q86certa/local-gpu" --note 'Check early projection reads with partial sum recovery'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p128a86 --out-dir "/tmp/tpow-jobs/q86certb/local-gpu" --note 'Check early projection reads with partial sum recovery'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p86h --out-dir "/tmp/tpow-jobs/q86certh/local-gpu" --note 'Check early projection reads with partial sum recovery'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p128h86 --out-dir "/tmp/tpow-jobs/q86certc/local-gpu" --note 'Check early projection reads with partial sum recovery'
```

| Check | TOPS | Peak % | Spread % | MHz | W | Max C | CPU | Audits | Mask |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| q86certa | 1097.471 | 65.70 | 0.499 | 1466.25 | 200.24 | 57.0 | 0.0194 | 1032 | 0x4 |
| q86certb | 1107.791 | 66.31 | 0.581 | 1478.75 | 198.57 | 55.0 | 0.0196 | 1032 | 0x4 |
| q86certh | 1104.519 | 66.12 | 0.906 | 1488.75 | 197.67 | 53.0 | 0.0195 | 1032 | 0x4 |
| q86certc | 1107.431 | 66.29 | 0.654 | 1468.75 | 197.46 | 51.0 | 0.0196 | 1032 | 0x4 |

## Full-worker timing

Six pairs in rotating forward and reverse order across nine workers.
Separate random inputs for each trial, equal for all workers within a
trial. Verified seed, range and stream equality on each. The first table
uses ready43 as reference. Change is the mean percent change of the sums
in each pair. SE is in percentage points.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py ready43 m128a83 p128h73 p128a86 p128h86 m83a p73h p86a p86h
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q86time | ready43 | 12 | 1041.121 | 62.32 | 1.944 | 1050.00 | 307.88 | 59 | 0x4 | 0.0142 | +0.000 | 0.000 | 0/6 |
| q86time | m128a83 | 12 | 1047.508 | 62.71 | 1.318 | 1083.75 | 307.49 | 59 | 0x4 | 0.0144 | +0.666 | 0.098 | 6/6 |
| q86time | p128h73 | 12 | 1047.726 | 62.72 | 1.453 | 1080.00 | 307.51 | 59 | 0x4 | 0.0144 | +0.652 | 0.118 | 6/6 |
| q86time | p128a86 | 12 | 1050.207 | 62.87 | 1.453 | 1095.00 | 307.56 | 59 | 0x4 | 0.0145 | +0.983 | 0.216 | 6/6 |
| q86time | p128h86 | 12 | 1049.774 | 62.84 | 1.442 | 1080.00 | 307.62 | 59 | 0x4 | 0.0144 | +0.976 | 0.251 | 6/6 |
| q86time | m83a | 12 | 1048.620 | 62.77 | 1.202 | 1080.00 | 307.69 | 60 | 0x4 | 0.0144 | +0.848 | 0.255 | 6/6 |
| q86time | p73h | 12 | 1048.319 | 62.75 | 1.024 | 1076.25 | 307.66 | 59 | 0x4 | 0.0144 | +0.892 | 0.211 | 6/6 |
| q86time | p86a | 12 | 1050.475 | 62.88 | 0.983 | 1080.00 | 307.69 | 60 | 0x4 | 0.0144 | +1.023 | 0.208 | 6/6 |
| q86time | p86h | 12 | 1050.614 | 62.89 | 0.960 | 1083.75 | 307.42 | 59 | 0x4 | 0.0144 | +1.054 | 0.204 | 6/6 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q86time | p128a86 | p128h73 | +0.329 | 0.192 | 5/6 | -0.200 | +1.160 |
| q86time | p128h86 | p128h73 | +0.322 | 0.208 | 5/6 | -0.308 | +1.190 |
| q86time | p128h86 | m128a83 | +0.308 | 0.171 | 5/6 | -0.242 | +1.021 |
| q86time | p128a86 | m128a83 | +0.315 | 0.151 | 5/6 | -0.112 | +0.991 |
| q86time | p86a | p73h | +0.131 | 0.108 | 5/6 | -0.409 | +0.277 |
| q86time | p86h | p73h | +0.161 | 0.094 | 5/6 | -0.299 | +0.297 |
| q86time | p86a | m83a | +0.175 | 0.143 | 5/6 | -0.477 | +0.574 |
| q86time | p86h | m83a | +0.206 | 0.134 | 5/6 | -0.367 | +0.642 |
| q86time | p86a | p128a86 | +0.040 | 0.099 | 4/6 | -0.282 | +0.392 |
| q86time | p86h | p128h86 | +0.078 | 0.132 | 4/6 | -0.391 | +0.589 |

All four versions beat ready43 in all six pairs. The largest gain was
1.054% in p86h. The one-call differences of over 2% above did not persist.
Each version gained against its earlier rolling projection in five of six
pairs, by 0.131 to 0.329% on average. All four beat the corresponding
central handoff by 0.175 to 0.315% in the same comparison. The compiler
differences between matched versions were smaller than the uncertainty in
those differences. The results are promising for the fourth rank in the
projection. Check the effect of using the opening pair in the same worker
and before adopting either path repeat on an independent allocation.
