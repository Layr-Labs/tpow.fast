# Next-step evaluation and H100 measurement harness (2026-12-31)

Scope: the five priority actions from the 2026-12-30 retrospective:

1. Build an H100 ABBA harness and a lightweight smoke test.
2. Obtain H100 profile evidence (ncu/nsys or the best available telemetry).
3. Isolate the five candidate changes on base `5a55383c`, reverting the L3
   bias 14/10 extension first.
4. Fix `exp/p5-setup-overlap` with a stream/event dependency or discard it.
5. Evaluate a 384-thread producer split and Y2 energy reduction, and implement
   only changes with evidence.

The active ranked hardware is an H100 NVL 94GB; the local development host is
an RTX 5090 32GB (sm_120) with no H100 NVL. Yukon submissions reach the H100
through the trusted `benchmark-h100-nvl.yml` workflow, which exposes the
ranked score and official telemetry but not an interactive shell or profiler.

## 1. ABBA and smoke harness

True same-session ABBA must run on an H100 host. The prepared harness is
`/tmp/tpow-abba/h100_abba.sh` (in the session workspace) and is reproduced
below. It builds both solvers with the ranked `sm_90a` flags, runs a small
smoke first, then runs `A B B A` for each round and reports medians and paired
differences.

```bash
# On an H100 NVL host, from the trusted repo root:
#   tools/h100_abba.sh <solver-A-src-dir> <solver-B-src-dir> [rounds]
# The script builds both solvers, runs:
#   tpow-bench --leaderboard leaderboards/h100-nvl.json --solver <bin> \
#     --units 8192 --warmup 0 --trials 1 --audit 64   # smoke
# then full official-length A B B A runs:
#   tpow-bench --leaderboard leaderboards/h100-nvl.json --solver <bin> \
#     --out-dir results/h100-nvl/abba/<tag>
```

Lightweight smoke on an H100 host:

```bash
# tools/h100_smoke.sh <solver-src-dir>
# Equivalent core command:
tpow-bench --leaderboard leaderboards/h100-nvl.json --solver <bin> \
  --out-dir results/h100-nvl/smoke --units 8192 --warmup 0 --trials 1 \
  --audit 64 --note smoke
jq '{score, audit_failures: .metrics.audit_failures,
     median_seconds: .metrics.median_seconds}' results/h100-nvl/smoke/score.json
```

The ranked Yukon submission path cannot pass `--units`/`--trials` overrides:
`benchmark-gpu.yml` invokes `./benchmark.sh --track h100-nvl` with no extra
arguments. Therefore the smoke test must run on an H100 shell or a dedicated
non-ranked H100 job. The remote fallback is `/tmp/tpow-abba/yukon_abba.sh`,
which submits `A B B A` through Yukon; it is not same-session ABBA because
each submission is a separate runner allocation and the account permits one
in-flight submission.

## 2. H100 profiling evidence

A dedicated H100 `ncu`/`nsys` run is not reachable through the Yukon
submission workflow: the workflow runs only the trusted `benchmark.sh`, sets
`TPOW_QUIET_WORKER=1`, and does not allow arbitrary commands or profiler
attachments. The prepared H100 profiling script is
`/tmp/tpow-abba/h100_profile.sh` (in the session workspace). It builds the
ranked `sm_90a` solver and profiles an unofficial `local-gpu` run (no thermal
gate, no ranked score) with:

```bash
# Nsight Systems: launch gaps and kernel times
nsys profile --sample=none --cpuctxsw=none --trace=cuda \
  --force-overwrite=true -o results/h100-nvl/profile/nsys \
  env TPOW_UNSAFE_NO_SANDBOX=1 TPOW_ALLOW_FORK=1 TPOW_QUIET_WORKER=0 \
  ./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json \
    --solver results/h100-nvl/profile/solver --out-dir results/h100-nvl/profile/nsys-run \
    --units 8192 --warmup 0 --trials 1 --audit 64 --note nsys

# Nsight Compute: tensor pipe, warp stalls, L2/DRAM, clocks
ncu --target-processes all --set detailed --force-overwrite \
  -o results/h100-nvl/profile/ncu \
  env TPOW_UNSAFE_NO_SANDBOX=1 TPOW_ALLOW_FORK=1 TPOW_QUIET_WORKER=0 \
  ./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json \
    --solver results/h100-nvl/profile/solver --out-dir results/h100-nvl/profile/ncu-run \
    --units 8192 --warmup 0 --trials 1 --audit 64 --note ncu
```

These are unofficial profiling runs; they must never be submitted as ranked
scores. On the local RTX 5090 the `sm_90a` WGMMA path is disabled (the
`mma()` helper is a no-op outside `CUTE_ARCH_MMA_SM90A_ENABLED`), and the
solver's H100 NVL homed activation allocation exceeds 32GB, so local ncu/nsys
cannot provide H100 evidence. The local profiler inventory is Nsight Compute
2022.3.0 (no `nsys` binary). Prior notes in `campaign.md` and `frontier.md`
record that Nsight Compute returned `ERR_NVGPUCTRPERM` on the H100 SXM host,
while Nsight Systems traces were available on H100 NVL hosts; a current
H100 NVL trace requires an interactive H100 shell, which the Yukon CLI does
not expose.

### Best available H100 telemetry (official submissions)

The official telemetry is the only H100 evidence currently reachable. It
reports median trial seconds, median SM clock, median power, maximum
temperature, spread, and per-trial CPU cores. Energy per op is estimated as
`power_w_median * median_seconds` (ops per trial are fixed), relative to the
`p1-producernap` row.

| Branch | Score (TOPS) | Median s | Power (W) | SM MHz | Spread % | Temp C | Energy/op rel. |
|---|---:|---:|---:|---:|---:|---:|---:|
| `p1-producernap` | 1324.717 | 6.8392 | 363.23 | 1421.7 | 0.272 | 56 | 1.00000 |
| `phoenix-jk-nowire` | 1324.700 | 6.8393 | 363.22 | 1425.8 | 0.222 | 56 | 1.00000 |
| `candidate` | 1324.671 | 6.8394 | 362.09 | 1424.6 | 0.419 | 56 | 0.99691 |
| `p1-parc4` | 1324.336 | 6.8411 | 362.93 | 1421.8 | 0.174 | 56 | 0.99948 |
| `phoenix-cs2r-frontemptysleep` | 1324.254 | 6.8416 | 362.98 | 1424.6 | 0.237 | 56 | 0.99967 |
| `p1-clustersched` | 1324.249 | 6.8416 | 362.60 | 1424.6 | 0.219 | 56 | 0.99863 |
| `p1-frontemptysleep` | 1323.982 | 6.8430 | 362.06 | 1426.0 | 0.269 | 55 | 0.99735 |
| `phoenix-cs2r-w5mcast` | 1323.915 | 6.8433 | 365.87 | 1422.5 | 0.167 | 56 | 1.00789 |
| `p1-fh32` | 1323.824 | 6.8438 | 362.53 | 1423.4 | 0.257 | 56 | 0.99875 |
| `p2-backnvl5d-candidate` | 1319.945 | 6.8639 | 363.64 | 1419.7 | 0.306 | 58 | 1.00475 |
| `integration-v1` | 1319.421 | 6.8666 | 363.82 | 1420.1 | 0.342 | 58 | 1.00564 |
| `phoenix-cs2r-w16issue` | 1287.217 | 7.0384 | 353.20 | 1462.6 | 0.322 | 56 | 1.00073 |
| `integration-v3` | 1283.830 | 7.0570 | 353.92 | 1456.7 | 0.356 | 57 | 1.00542 |
| `integration-v2` | 1283.619 | 7.0581 | 354.03 | 1456.5 | 0.362 | 57 | 1.00589 |

Base `5a55383c` (submission `4548e291`) scored 1326.158 TOPS at 6.831748 s,
362.41 W, 1426.2 MHz, spread 0.362%, temp 55 C.

Interpretation: the `w16issue` branch raises clock to 1462.6 MHz and lowers
power to 353.2 W while slowing down to 7.038 s; its energy/op is essentially
unchanged (1.0007), so the loss is issue/stall efficiency, not energy.
`p2-backnvl5d` and `integration-v1` show lower clock and slightly higher
energy, consistent with extra power/placement cost. `w5mcast` raises energy
by 0.79% and power by 365.9 W. These observations support the previous
conclusion that power-only roofline reasoning is insufficient without a
warp-stall profile.

## 3. Candidate isolation branches on base `5a55383c`

The five candidate changes were split into one-change branches on top of
`5a55383c`; `cand-no-l3bias` contains the other four with the L3 bias
extension reverted.

| Branch | Commit | Change |
|---|---|---|
| `exp/iso-l3bias` | `37fde4d9` | `KEEP_L3MID` 11 -> 14, `HOME_SIDE_BP` 4 -> 10 |
| `exp/iso-l2p256` | `f28340c7` | `X_TMA_L2P` 128 -> 256 + L2_256B descriptor |
| `exp/iso-fpns4` | `23a1a8df` | `FP_NS` 3 -> 4 |
| `exp/iso-probes24` | `12ed019c` | page-probe loops 12 -> 24 samples |
| `exp/iso-fpguard` | `671994d3` | fastperm `wgmma_dist_kernel` single-writer guard |
| `exp/cand-no-l3bias` | `6a8ef4a7` | four changes above, no L3 bias 14/10 |

All six built for `sm_90a` (rc=0) and passed the 2-unit host KAT. `ptxas -v`
shows `iso-l3bias` L34 `<4,2>` rises from 163 to 168 registers and L34 `<4,4>`
stays 168; `cand-no-l3bias` keeps L34 `<4,2>` at 163 and `<4,4>` at 168, all
STACK:0, spills 0/0. H100 ranked results are recorded in section 6.

## 4. p5 setup-overlap fix

The p5 failure was in the setup-overlap path: `column_rows_kernel` was
launched on the high-priority `S.side_mid` stream without waiting for the
producer launch-completion event `S.fp_in`. The waiting blocks could occupy
SMs before all `prg_beside_kernel` blocks were resident and starve the
producer. `exp/p5-fixed` (`06740fa8`) adds:

```cpp
CK(cudaStreamWaitEvent(S.side_mid, S.fp_in, 0));
```

before launching `column_rows_kernel` in `make_model_front_beside`. The
branch builds `sm_90a` (rc=0), passes the 2-unit host KAT, and has STACK:0
with no spills in ptxas. The ranked H100 result is recorded in section 6.

## 5. 384-thread producer split and Y2 energy reduction

### 384-thread producer split

The current hidden kernels use 384 threads (three 128-thread warpgroups) to
compute a 192x256 tile; each warpgroup handles a 64-row slice. A fourth
producer warpgroup would require 512 threads and 160 registers for three
compute warpgroups plus 32 for the producer, exactly 65,536 registers. The
existing evidence in `campaign.md` and `frontier.md` is decisive:

- A fourth dedicated warpgroup with the full `m64n256k32` WGMMA hits ptxas
  C7602 (requires 154 registers against the 128-register entry target).
- Splitting to two `m64n128k32` operations (`pg10` through `pg46`) compiles
  without spills for some variants but is **3.5% to 4.9% slower** than base
  in the paired H100 screens (`frontier.md`).
- The 384-thread alternative would use only two compute warpgroups (128 rows)
  and one producer warpgroup; it reduces tensor-core work per CTA and changes
  the tile shape, with no evidence that it recovers the loss.

Therefore no 384-thread producer-split code was added. This is an
evidence-backed rejection, not an unverified omission.

### Y2 energy reduction

The plan's estimate is 67,108,864 rows x 4096 B x 2 (write+read) = 549.8 GB
per trial. At 6.83 s that is about 80.5 GB/s, far below H100 NVL HBM
bandwidth; bandwidth is not the bottleneck. Energy is plausible (roughly
3-6 W depending on pJ/bit), but this is not measured by the official
telemetry. The existing cache-policy notes already record:

- `TPOW_Y3_EN_PURE=1` and `TPOW_SUP_L2_EN=1` were kept in the prior solver.
- `TPOW_POL_HOIST=1` was negative (+1.44 W, -9.8 MHz).
- `TPOW_HX3` normal-priority cache policy was negative (1297.323 TOPS on an
  older base); intermediate cache hints were also negative.

No new Y2 cache-policy change was added without an H100 ncu DRAM/energy
profile. The prepared `h100_profile.sh` is the path to measure it.

## 6. Ranked H100 results for the new branches

| Branch | Submission | Score (TOPS) | Status | Median s | Power W | SM MHz | Spread % | Audit |
|---|---|---:|---:|---|---:|---:|---:|---:|---|
| `exp/cand-no-l3bias` | `0dfb7d38` | 1324.116 | rejected | 6.84228 | 363.22 | 1425.6 | 0.221 | 0 failures |
| `exp/iso-l3bias` | `cd4f1154` | 1324.862 | rejected | 6.83843 | 362.38 | 1425.6 | 0.256 | 0 failures |
| `exp/p5-fixed` | `6ffe3bac` | 1324.273 | rejected | 6.84147 | 362.94 | 1424.4 | 0.191 | 0 failures |
| `exp/iso-l2p256` | `27cfb4f0` | 1324.094 | rejected | 6.84240 | 362.37 | 1423.8 | 0.271 | 0 failures |
| `exp/iso-fpns4` | `85e76277` | 1324.066 | rejected | 6.84254 | 363.10 | 1426.2 | 0.193 | 0 failures |
| `exp/iso-probes24` | `01b3cde8` | 1324.213 | rejected | 6.84178 | 362.23 | 1426.2 | 0.200 | 0 failures |
| `exp/iso-fpguard` | `f1b771df` | 1325.125 | rejected | 6.83707 | 363.18 | 1424.8 | 0.173 | 0 failures |
| base `5a55383c` control | `3d3615ee` | 1324.888 | rejected | 6.83829 | 363.04 | 1423.0 | 0.271 | 0 failures |
| `exp/fpguard-l3bias` | `65b33fe7` | 1324.854 | rejected | 6.83847 | 362.75 | 1424.6 | 0.178 | 0 failures |

`cand-no-l3bias` (candidate with L3 bias 14/10 reverted) scored 1324.116,
which is 0.555 TOPS below candidate 1324.671 and 2.042 TOPS below the
earlier base 1326.158. `iso-l3bias` (base + L3 bias 14/10 only) scored
1324.862, 1.296 TOPS below the earlier base and 1.91 TOPS above
`cand-no-l3bias`. Thus the L3 bias extension alone is below the earlier
base, but it is not the dominant cause of the candidate regression; the
remaining four candidate changes are also not recovering the base score.
`p5-fixed` completed the full ranked run with 0 audit failures (1324.273
TOPS), confirming that the `S.fp_in` launch-completion wait prevents the
previous Benchmark-step hang. Its score is below `exp/phoenix-jk` 1325.372
and the earlier base 1326.158, so setup overlap is functionally fixed but
not a performance win. `iso-l2p256` (base + TMA L2_256B promotion only) scored 1324.094,
2.064 TOPS below base, so the 256B promotion is negative on the current
base despite its positive public V5 interleaved result. `iso-fpns4` (base +
FP_NS=4 only) scored 1324.066, 2.092 TOPS below base; its median seconds are
10.8 ms longer than base at the same 1426.2 MHz median clock. `iso-probes24`
(base + 24-sample page probes only) scored 1324.213, also below base; the
extra init-only samples do not improve the ranked result beyond noise.
`iso-fpguard` (base + fastperm single-writer guard only) scored 1325.125,
the highest of the new isolation branches. Its 0.173% spread is the tightest
of the isolation runs. The contemporaneous base `5a55383c` control scored
**1324.888** (0.271% spread, 1423.0 MHz, 363.04 W), not the earlier 1326.158.
Thus the earlier 1326.158 was not reproduced under the current runner
conditions; all 2026-12-31 isolation branches cluster between 1324.066 and
1325.125, and `iso-fpguard` is only +0.237 TOPS (+0.018%) above the
contemporaneous base, well inside the 0.17-0.27% spread. No isolation branch
demonstrates a significant gain, and the 1326.158 official score remains the
historical best but is not a same-day control. The `fpguard-l3bias`
combination scored 1324.854, 0.034 TOPS below the contemporaneous base
control and well inside the 0.18-0.27% spread. All 2026-12-31 branches are
therefore statistically tied with the contemporaneous base around 1324.9
TOPS; none is a confirmed improvement, and none approaches the 1330.652
promotion bar.
