# Shorter opening in the full worker

## Hypothesis before integration, 2026-12-19 UTC

The [new opening](shortopening.md) saves memory traffic for both products
while moving the off-grid work into the central part of the schedule. The
first two screens point to a gain of about half a percent in isolation
against the [longer opening](tworeleases.md), possibly an extra 0.2 to 0.4
percent when running all the layers. Test b and i with the R86a final
pair, keeping all weight and digest paths unchanged. Also build a special
test binary to force retries on both sets of opening readers and in the
last pair on every batch. Require the exact full output on boundary
intervals, the ordinary local harness, and a gain against the other
complete builds before considering promotion.

## Integration checks

Use the same buffers as in [the earlier combination](tworeleases.md). Give
the short opening 4096 words at the top of the second activation
allocation. Use row 448 and up for the embedding ring, no separate side
prefill, a second launch starting at row 32 and 32 blocks for recovery
before the last 4 steps. Wait for layer 2 weights on the first batch. Keep
the existing guard for availability of both cooperative launches. Layer 2
outputs are in the first activation allocation. Use the same projected
pair and leave the shorter final grid alone.

The b and i versions use the corresponding sc94 kernels. z uses sc94u with
simulated misses on both groups at iteration 136. It also forces one
reader to miss in projection at iteration 137. Host comparisons verified
the schedules and launch arguments against those builds and the projected
regions against p86a or p86z. All three sandbox host checks passed with
the same two known digests.

```
for l in b i z; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/t97$l" tests/vectors/tpow-v1.json 2
done
for l in i b; do
    TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/t97$l" sm_90a "$tmp/bin134/t128${l}97"
done
```

CUDA 13.4.92, using the same build command as p86a with the new
translation unit, used 162 registers for co_pair in all three workers.
CUDA 12.8.93 used 162 on t128b97 and 168 on t128i97. No C751 warnings.
Each of the five workers retained all 41 encoded kernel bodies of the
corresponding p86a, p86z or p128a86. No suspicious polling patterns or
local memory operations in co_pair, co_side, again16 or feed_first in
these builds. No changes to the projection.

## Control

2026-12-19 UTC on a stock H100 NVL at default 310 W, driver 595.112.07,
EPYC 9374F 32-Core. First tested the unmodified fdb2f20 executable built
with CUDA 13.4.92. The known-answer check passed. The two 4,194,304-unit
calls gave a median 983.569 TOPS, 58.88% of nominal peak, spread 0.480%,
975 MHz, 308.33 W, 50 °C maximum, mask 0x4 and 0.0076 CPU cores maximum.
All comparisons on this rental are development results.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig`

## Comparing complete returns

```
REPLAY=1 timeout -k3 299 python3 -u /workspace/scope/bounds35.py ready43 p128a86 o128h88 t128b97 t128i97 p86a o88h t97b t97i t97z
RAYON_NUM_THREADS=5 ./ref35 <q97bounds.samples | tee q97bounds.rust
```

All ten workers passed the initial known answer checks and agreed on the
complete digest stream across all 53 calls with 7939172 units each, 47
seeds and nine intervals reaching the domain limit. The Rust reference
agreed on 192 distinct units over 31 seeds. The table shows one historical
4194304-unit replay per worker. No power, frequency, temperature or spread
measurements in this test. Only use it as a correctness check. The z build
forces a substantial fraction of the work to be repeated. Compare paired
runs without that change.

| Worker | TOPS | Peak % | CPU |
|---|---:|---:|---:|
| ready43 | 972.468 | 58.21 | 0.0097 |
| p128a86 | 983.103 | 58.85 | 0.0098 |
| o128h88 | 978.931 | 58.60 | 0.0086 |
| t128b97 | 981.657 | 58.76 | 0.0065 |
| t128i97 | 980.445 | 58.69 | 0.0087 |
| p86a | 976.542 | 58.46 | 0.0086 |
| o88h | 975.155 | 58.38 | 0.0086 |
| t97b | 977.056 | 58.49 | 0.0097 |
| t97i | 978.559 | 58.58 | 0.0097 |
| t97z | 843.376 | 50.49 | 0.0093 |

## Local GPU profile

Ran the unmodified local-gpu profile without overrides on each of the four
ordinary binaries. The rental did not have the ranked sandbox, so the
remote checks used the explicitly unsandboxed local mode. Used a separate
directory for each worker and verified the transferred executable hashes.
Each passed all 512 conformance checks and 1032 audited units. Test a uses
t97b, b uses t128b97, i uses t97i and j uses t128i97. No samples with a
measured CPU usage above 0.0191 cores.

```
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/$name --out-dir "$out" --note 'Check 256 opening steps with two independent groups'
```

| Test | TOPS | Peak % | Spread % | MHz | W | Max °C | Max cores | Audits | Mask |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| q97certa | 1079.956 | 64.65 | 0.821 | 1473.75 | 206.55 | 67.0 | 0.0191 | 1032 | 0x4 |
| q97certb | 1081.142 | 64.72 | 0.542 | 1485.00 | 206.11 | 65.0 | 0.0000 | 1032 | 0x4 |
| q97certi | 1078.024 | 64.53 | 1.602 | 1481.25 | 205.41 | 62.0 | 0.0190 | 1032 | 0x4 |
| q97certj | 1080.403 | 64.68 | 0.895 | 1482.50 | 205.16 | 61.0 | 0.0000 | 1032 | 0x4 |

## Paired timing

Alternate the workers with reversed order in every second pass, using
identical new inputs within a pass. Report the mean gain for ratios of
sums and its standard error in percentage points. The timings are for
1013760-unit calls to cover 80 full grids per call. Check every returned
digest between workers for each input.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py ready43 p128a86 o128h88 t128b97 t128i97 p86a o88h t97b t97i
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q97time | ready43 | 12 | 966.358 | 57.85 | 1.899 | 967.50 | 308.21 | 70 | 0x4 | 0.0134 | +0.000 | 0.000 | 0/6 |
| q97time | p128a86 | 12 | 975.222 | 58.38 | 1.791 | 990.00 | 308.26 | 70 | 0x4 | 0.0134 | +0.776 | 0.171 | 5/6 |
| q97time | o128h88 | 12 | 975.412 | 58.39 | 1.581 | 997.50 | 308.33 | 70 | 0x4 | 0.0134 | +1.039 | 0.171 | 6/6 |
| q97time | t128b97 | 12 | 976.987 | 58.48 | 2.206 | 1005.00 | 308.23 | 70 | 0x4 | 0.0134 | +1.116 | 0.065 | 6/6 |
| q97time | t128i97 | 12 | 979.238 | 58.62 | 3.619 | 997.50 | 308.27 | 70 | 0x4 | 0.0136 | +1.507 | 0.285 | 6/6 |
| q97time | p86a | 12 | 976.334 | 58.45 | 3.262 | 990.00 | 308.24 | 70 | 0x4 | 0.0134 | +1.013 | 0.294 | 6/6 |
| q97time | o88h | 12 | 976.260 | 58.44 | 2.845 | 990.00 | 308.12 | 70 | 0x4 | 0.0180 | +1.130 | 0.234 | 6/6 |
| q97time | t97b | 12 | 978.201 | 58.56 | 2.520 | 1005.00 | 308.20 | 70 | 0x4 | 0.0135 | +1.530 | 0.241 | 6/6 |
| q97time | t97i | 12 | 980.388 | 58.69 | 2.646 | 1005.00 | 308.08 | 70 | 0x4 | 0.0137 | +1.569 | 0.255 | 6/6 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q97time | t128b97 | p128a86 | +0.339 | 0.125 | 5/6 | -0.015 | +0.869 |
| q97time | t128i97 | p128a86 | +0.726 | 0.234 | 5/6 | -0.025 | +1.569 |
| q97time | t128i97 | o128h88 | +0.463 | 0.218 | 4/6 | -0.172 | +1.305 |
| q97time | t97b | p86a | +0.513 | 0.133 | 6/6 | +0.213 | +1.066 |
| q97time | t97i | p86a | +0.551 | 0.099 | 6/6 | +0.239 | +0.887 |
| q97time | t97i | o88h | +0.434 | 0.054 | 6/6 | +0.303 | +0.647 |
| q97time | t97i | t128i97 | +0.062 | 0.117 | 4/6 | -0.411 | +0.381 |
| q97time | t97b | t128b97 | +0.410 | 0.221 | 6/6 | +0.038 | +1.501 |
| q97time | t97i | t97b | +0.038 | 0.061 | 4/6 | -0.178 | +0.246 |

## Decision

The highest mean gain against ready43 was 1.569% on t97i. The first pair
contributed 2.818% and each later pair was in the narrower range 1.145% to
1.521%. The median of the six paired gains was 1.332%. The direction was
consistent even against p86a and o88h. The latter comparison gave a gain
of 0.434% with standard error 0.054 and six positive results, as predicted
when the [standalone opening](shortopening.md) was shortened. The CUDA
12.8 build of i also gained in all six pairs against ready43. Keep i as a
full-worker candidate. The gap between this improvement and the current
ranked target warrants longer checks. The local 310 W result cannot
establish an official rank.
