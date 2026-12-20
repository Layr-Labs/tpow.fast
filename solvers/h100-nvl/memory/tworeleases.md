# Worker with handoffs on both pairs

## Hypothesis before editing, 2026-12-19 UTC

The projection worker [with a fourth reader](lastrelease.md) cleared both
the CPU and GPU checks. A single 4194304-unit replay on this H100 NVL ran
2.33% faster than the archived ready43 for one of the CUDA 12.8 builds.
This is a preliminary result and the paired tests are still pending. Test
the combination of the opening with 232 visits and the last pair with 231.
The [opening handoff](sideopening.md) passed every byte comparison and the
independent timeout tests on the same board. The possible additional gain
is about 0.3 to 0.6% over the projection change alone. First verify code
generation and identify any spills at both compiler versions. Compare
against the projected worker on device if the first-pair test supports
more work on it.

Keep both pairs separate, retaining the direct opening outside the graph.
Use the existing two activation allocations. Each pair gets its own
cleared gates, reusing the area beyond the active intermediate. Keep the
ordinary path available if support checks fail. No dependency can cross
from the end of one grid to a later request.

## Arrangement and initial checks

In the opening worker, place the 110+18 prefill, the permanent handoff
positions and the rolling slots in the second activation allocation. The
two fast ranks place their reusable rows starting at tile row 424 and the
slow one starts at 432. The embedding uses space at row 448 and up, with
16 tiles reserved for the main ring and 18 for the separate side pass.
Counters start 12288 bytes from the end of the allocation. Layer 2 outputs
occupy the first allocation. The projection worker can then use the other
allocation and all its own pointers as before.

o88a and o88h combine the a and h versions of the opening with p86a. Both
host checks passed with the same digest pair as the projection check. Also
compared the projected and opening kernel bodies with the already tested
variants and checked the two independent weight pointers, the launch
offsets, retry counts and the boundary of the prefix.

```
for l in a h; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/o88$l" tests/vectors/tpow-v1.json 2
    TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/o88$l" sm_90a "$tmp/bin134/o128${l}88"
done
```

All four workers retained the 41 encoded kernel bodies of the
corresponding p86a or p128a86 and added eight opening specializations. No
local loads or stores or suspected polling issues in the four main kernels
per worker checked with the disassembly script. In CUDA 13.4.92, o88a used
168 registers and 16 barriers in co_pair while o88h used 162 registers and
ten barriers. Both used 164 registers in co_side, 156 in again16 and 166
in feed_first. The CUDA 12.8.93 builds used 162 registers in co_pair and
matched the others in the last three kernels.

The first few direct pairs on the opening alone suggest that the h
configuration could improve on the independent control. Include a
verification worker o88z that forces misses on both pairs at different
visits. Use block 13 at step 138 on the first pair and block 13 at step
137 on the projected pair. Each must replay at least 94 steps when used on
a full grid. Compare outputs at both full and partial grid sizes before
timing the unmodified versions.

On the direct comparison of the opening kernels the phase-zero version f
came first at +1.257% over the independent pair. h gave +1.171% and a
+1.054%. For an additional build, combine f with the same p86a. Check
whether the extra register on the standalone independent kernel changes
the worker's allocation and compare against a and h on both compilers if
viable. o88z also passed the host test, including the second unit digest.

The phase-zero worker f passed the same host test and layout checks on the
two pairs. Its combined opening kernel used 168 and 162 registers in CUDA
13.4.92 and 12.8.93, respectively. Side kernels used 165 and retries 157.
For z on 13.4.92 the corresponding counts were 168, 164 and 156. All three
kept 41 earlier kernels and added eight, with no local loads or stores or
suspected polling issues in the four newly checked large kernels.

## Baseline and comparison

NVIDIA H100 NVL, default 310 W, driver 595.112.13, AMD EPYC 9654,
2026-12-19 UTC. On the same allocation as the
[opening](independentcluster.md), [last pair](independentprojection.md)
and [placement](sideplacement.md) experiments. No changes to clocks or
power. The untouched fdb2f20 worker built with CUDA 13.4.92 passed its
KATs and ran at 1054.677 and 1054.765 TOPS, median 1054.721 or 63.14% of
nominal, spread 0.008%. Median 1057.50 MHz, 307.77 W, maximum 46 °C, mask
0x4, maximum 0.0105 CPU cores. All measurements here are local.

Compare to the exact ready43 worker, with both builds of p86a as
additional controls. CUDA 12.8.93 for ready43, p128 and o128, 13.4.92
otherwise. Take a separate CPU reference sample across the ranges tested.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 299 python3 -u /workspace/scope/bounds35.py ready43 p128a86 o128a88 o128f88 o128h88 p86a o88a o88f o88h o88z
RAYON_NUM_THREADS=5 ./ref35 <q88bounds.samples | tee q88bounds.rust
```

All ten known answer checks passed. The full digest streams matched across
all 53 requests, 7939172 units per worker and 47 seeds, with nine requests
ending exactly at the upper limit. The Rust calculation matched the 192
sampled positions across 31 seeds. The table shows the single 4194304-unit
historical replay from those checks in the order tested. No power,
frequency, temperature or spread measurement for a single call. The z
build deliberately replays at least 94 steps of each pair per full grid.

| Worker | TOPS | Peak % | CPU |
|---|---:|---:|---:|
| ready43 | 1059.836 | 63.44 | 0.0117 |
| p128a86 | 1064.355 | 63.71 | 0.0106 |
| o128a88 | 1061.970 | 63.57 | 0.0105 |
| o128f88 | 1064.113 | 63.70 | 0.0117 |
| o128h88 | 1062.074 | 63.58 | 0.0117 |
| p86a | 1063.051 | 63.64 | 0.0106 |
| o88a | 1064.061 | 63.70 | 0.0117 |
| o88f | 1063.291 | 63.65 | 0.0117 |
| o88h | 1063.277 | 63.65 | 0.0117 |
| o88z | 881.694 | 52.78 | 0.0117 |

## Full local-gpu checks

All six builds passed all 512 conformance checks and 1032 audits apiece.
Same unmodified local-gpu profile and no-sandbox option on the development
card as [the previous test](lastrelease.md). These short runs include the
benchmark's own warm-up. All are unofficial.

```
cd /workspace/scope
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o88a --out-dir "/tmp/tpow-jobs/q88certa/local-gpu" --note 'Check early reads with recovery in both pairs'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o128a88 --out-dir "/tmp/tpow-jobs/q88certb/local-gpu" --note 'Check early reads with recovery in both pairs'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o88f --out-dir "/tmp/tpow-jobs/q88certf/local-gpu" --note 'Check early reads with recovery in both pairs'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o128f88 --out-dir "/tmp/tpow-jobs/q88certg/local-gpu" --note 'Check early reads with recovery in both pairs'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o88h --out-dir "/tmp/tpow-jobs/q88certh/local-gpu" --note 'Check early reads with recovery in both pairs'
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o128h88 --out-dir "/tmp/tpow-jobs/q88certi/local-gpu" --note 'Check early reads with recovery in both pairs'
```

| Check | TOPS | Peak % | Spread % | MHz | W | Max C | CPU | Audits | Mask |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| q88certa | 1105.870 | 66.20 | 0.643 | 1483.75 | 192.50 | 48.0 | 0.0196 | 1032 | 0x4 |
| q88certb | 1106.208 | 66.22 | 0.150 | 1500.00 | 192.27 | 48.0 | 0.0195 | 1032 | 0x4 |
| q88certf | 1108.117 | 66.33 | 0.829 | 1501.25 | 192.65 | 47.0 | 0.0197 | 1032 | 0x4 |
| q88certg | 1105.835 | 66.20 | 0.517 | 1516.25 | 191.55 | 47.0 | 0.0196 | 1032 | 0x4 |
| q88certh | 1108.686 | 66.37 | 1.151 | 1500.00 | 192.51 | 46.0 | 0.0196 | 1032 | 0x4 |
| q88certi | 1110.286 | 66.46 | 0.894 | 1488.75 | 192.44 | 46.0 | 0.0196 | 1032 | 0x4 |

## Full-worker measurements

Six pairs. Vary the first worker and reverse the order for the next trial.
Use new random inputs shared by all workers for each trial, compare every
stream and measure all output. The first table uses ready43 as reference.
Change is the mean percent gain in the ratio of sums of paired trials. SE
is in percentage points.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py ready43 p128a86 o128a88 o128f88 o128h88 p86a o88a o88f o88h
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q88time | ready43 | 12 | 1057.740 | 63.32 | 1.076 | 1080.00 | 307.51 | 60 | 0x4 | 0.0145 | +0.000 | 0.000 | 0/6 |
| q88time | p128a86 | 12 | 1065.017 | 63.75 | 1.185 | 1102.50 | 307.02 | 60 | 0x4 | 0.0098 | +0.731 | 0.109 | 6/6 |
| q88time | o128a88 | 12 | 1064.295 | 63.71 | 2.149 | 1110.00 | 306.85 | 59 | 0x4 | 0.0146 | +0.637 | 0.138 | 6/6 |
| q88time | o128f88 | 12 | 1064.838 | 63.74 | 1.997 | 1110.00 | 306.90 | 59 | 0x4 | 0.0146 | +0.628 | 0.202 | 5/6 |
| q88time | o128h88 | 12 | 1064.171 | 63.70 | 1.108 | 1110.00 | 306.96 | 59 | 0x4 | 0.0195 | +0.654 | 0.155 | 6/6 |
| q88time | p86a | 12 | 1064.587 | 63.73 | 1.243 | 1110.00 | 307.20 | 60 | 0x4 | 0.0146 | +0.718 | 0.137 | 6/6 |
| q88time | o88a | 12 | 1064.990 | 63.75 | 1.120 | 1110.00 | 306.99 | 60 | 0x4 | 0.0146 | +0.719 | 0.117 | 6/6 |
| q88time | o88f | 12 | 1065.524 | 63.78 | 0.824 | 1110.00 | 306.96 | 60 | 0x4 | 0.0195 | +0.790 | 0.052 | 6/6 |
| q88time | o88h | 12 | 1066.625 | 63.85 | 0.922 | 1110.00 | 306.69 | 60 | 0x4 | 0.0146 | +0.844 | 0.039 | 6/6 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q88time | o128a88 | p128a86 | -0.093 | 0.135 | 3/6 | -0.729 | +0.184 |
| q88time | o128f88 | p128a86 | -0.102 | 0.215 | 3/6 | -0.989 | +0.467 |
| q88time | o128h88 | p128a86 | -0.076 | 0.177 | 2/6 | -0.435 | +0.592 |
| q88time | o88a | p86a | +0.002 | 0.108 | 1/6 | -0.198 | +0.532 |
| q88time | o88f | p86a | +0.072 | 0.099 | 2/6 | -0.143 | +0.418 |
| q88time | o88h | p86a | +0.126 | 0.118 | 3/6 | -0.112 | +0.584 |
| q88time | o88a | o128a88 | +0.083 | 0.173 | 4/6 | -0.400 | +0.771 |
| q88time | o88f | o128f88 | +0.163 | 0.168 | 3/6 | -0.094 | +0.993 |
| q88time | o88h | o128h88 | +0.190 | 0.123 | 5/6 | -0.192 | +0.643 |

On this second NVL the projection alone improved on ready43 in all six
pairs on each compiler, by 0.731 and 0.718%. This supports the projection
change. All combined builds beat ready43 in at least five pairs. The
largest gain was 0.844%, SE 0.039, with o88h. None established a further
gain from the opening pair. The small gain on the 13.4.92 builds reversed
on 12.8.93, with all six incremental effects comparable to their
uncertainties. The two compilers did not give a clear winner. Keep the
simpler single change for comparison. Leave the two-pair version out of
the worker pending a better schedule. See also the
[profile](combinedtrace.md) and [boundary timing](digeststart.md).
