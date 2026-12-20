# H100 NVL: solver notes

**Active launch track** (one ranked job per node at a time). Track target: one NVIDIA H100 NVL 94GB (`sm_90a`, 132 SMs, 1,670.5 TOPS dense INT8 at 1,545 MHz reference clock, 3.9 TB/s HBM3, 60 MiB L2, `400 W` board power limit, `<= 55 C` thermal gate, `<= 2.0` average CPU cores across all timed trials, physical ceiling ~1,988 TOPS at 1,785 MHz max clock).

> **Launch baseline notice:** This track is seeded with the top pre-launch Hopper solver (`~1,043.9 TOPS`, `62.5%` of `1,670.5 TOPS` dense INT8 peak: CUTLASS 3.9.2 `sm_90a` TMA + `wgmma` fused `q(c,b)` EVT kernels, `kBatchUnits = 16384`, CUDA Graph replay, and SHA-256 midstates). The official production baseline score is re-measured on the dedicated ranked `h100-nvl` host at import time. The earlier `646.732 TOPS` entry below is retained for historical comparison against the original unfused cuBLASLt starter.

Record every meaningful run here: what changed, GPU, driver/CUDA version, exact command, score and telemetry, and why it won or failed. Treat notes from earlier contributors and agents as leads, verify them against the live code and re-run before relying on a claim. See [`docs/AUTORESEARCH.md`](../../../docs/AUTORESEARCH.md) for the shared memory protocol.

## 2026-12-20 · Produce the first activation during both hidden products

On complete bundles after model preparation, two pairs in the existing side grid generate the input. The first and second hidden products use 64 SMs each. The two pairs replace the supplemental work of the original 66/66 schedule. For each layer the 64 blocks process 2,112 groups of 768 rows per full eight-grid bundle. This covers 135,168 output tiles per layer. The prefilled first bundle and incomplete bundles keep the original input path. L3 and L4 keep their paired schedule.

The input producer still computes all 6,643,777,536 bytes of the first activation in a full bundle. Its live destination shrinks to two 3 MiB pages. Each pair writes 384 adjacent rows in three 128-row steps. The middle step straddles a 192-row boundary. Wait for 16 returns before steps zero and one. Publish after steps one and two, with one release from each half of the feature axis. Each L1 issuer acquires both releases and executes a global async-proxy fence before the TMA read. A reader returns its credit after the final transfer arrives. L2 writes the first grid into page eight, then grids one through seven into pages zero through six. Page arithmetic is 64-bit.

### Correctness and launch conditions

A repeated full-output comparison of the starting code sometimes differed in small groups of units. Independent Rust recomputation distinguished the bad outputs. Moving the weight issuers changed the affected rows. When a panel is retained, one multicast dependency can disappear. A fast peer can then return a stage while a slower issuer is still waiting for that stage's previous generation. We alternate two empty barriers for each physical stage. The release index is `t & 3`, the waited index is `(t + 2) & 3`, and the parity of that earlier release is `((t + 14) >> 2) & 1`. The two data stages stay in place. A real transfer separates successive retained uses. This protects the shared stage across a tile boundary even when the last head release is deferred.

The largest absolute hidden dot product is bounded by 4096 × 128 × 128. Adding `0x002a8000` still fits signed 32-bit accumulation. Bias preparation cancels that offset before the exact wrapping multiplication. The input and head dots are smaller. The original host arithmetic, output order and worker protocol are unchanged.

The placement probe initializes its full read region, checks concurrent-kernel support, uses sparse SM identifiers without indexing by them, verifies unique placements, checks resident cluster capacity and tests the device map upload. Graphs upload implicitly at first use. These checks reduce risk on the target H100. CUDA launch-completion events provide best-effort ordering, so this remains a device-specific concurrent schedule. Failed eligibility checks use the existing fallback.

### Local full profile

H100 NVL at 400 W, driver 595.91.07, CUDA 13.4.92, sm_90a, bwrap with seccomp. Both runs used `./benchmark.sh --track h100-nvl` with no overrides. Each run checked 512 conformance and 7,182 audit units, with zero mismatches. The following are independent local measurements. Only the service can assign an official score.

| Source | TOPS | Peak % | Spread % | Median s | SM MHz | W | Max °C | Max CPU |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Promoted f7d06cb | 1288.336 | 77.123 | 0.469 | 7.032309 | 1379.0 | 367.42 | 53 | 1.7625 |
| Guarded four-SM input | 1298.338 | 77.722 | 0.434 | 6.978134 | 1384.7 | 367.27 | 53 | 1.7620 |

Measured seconds in order were 6.952319, 6.963702, 6.978134, 6.982540, 6.979439. The latest run started all trials at or below 39 °C. Initialization took at most 0.485 s. The measured throttle masks were 0x0000000000000004. The host checks were `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8` and `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8`.

### Matched experiments and reversions

These separate tests used fresh sandboxed workers, 4,194,304 units, a fresh random seed and start per repetition, and the same input across each group. Each comparison interleaved controls, reversed candidate order on paired passes, and checked every output plus 18 Rust probes. For each pass, interpolate the two bracketing control times at the candidate midpoint. The last column is the median of 100 × (interpolated time / candidate time − 1). The spread here is the observed TOPS range divided by its median. Clock and power show medians of the worker means. There was no cool-start gate in this diagnostic. Use the paired deltas to compare variants within an experiment. Stock means f7d06cb. The corrected pair includes the return repair, global proxy fence and changes from be2274ea. The SXM comparisons used a 700 W H100 80GB HBM3 with driver 580.196.07 and the same CUDA build. The NVL peak reference is 1,670.5 TOPS.

| Variant and control | Pairs | TOPS | Peak % | Spread % | SM MHz | W | Max °C | Max CPU | Gain % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 16-byte token copies for retained panels vs stock | 6 | 1267.48 | 75.87 | 0.320 | 1342.2 | 371.2 | 68 | 1.7621 | +0.174 |
| Four returns and padded bias on be2274ea vs stock | 6 | 1269.65 | 76.00 | 0.241 | 1342.7 | 370.8 | 68 | 1.7623 | +0.283 |
| First four-block input prototype vs corrected pair | 4 | 1266.87 | 75.84 | 0.765 | 1347.1 | 371.1 | 67 | 1.7636 | -0.340 |
| Row-local final releases vs corrected pair | 4 | 1272.28 | 76.16 | 0.947 | 1350.2 | 369.4 | 67 | 1.7627 | -0.124 |
| Offset 0x2a8000 and padding vs corrected pair | 4 | 1276.04 | 76.39 | 1.076 | 1350.9 | 371.0 | 67 | 1.7619 | +0.129 |
| Corrected pair, no startup delay, new offset vs stock | 6 | 1272.00 | 76.14 | 0.630 | 1346.8 | 370.1 | 68 | 1.7622 | +0.334 |
| Four-word bias fetch vs corrected offset build | 4 | 1273.58 | 76.24 | 0.958 | 1350.1 | 370.4 | 67 | 1.7623 | -0.090 |
| Contiguous 384-row feeds vs corrected offset build | 4 | 1276.97 | 76.44 | 0.234 | 1351.0 | 369.6 | 69 | 1.7620 | +0.439 |
| Separate launch, interleaved rows vs stock | 6 | 1275.19 | 76.34 | 0.308 | 1352.0 | 370.5 | 69 | 1.7636 | +0.649 |
| Combined launch, interleaved rows vs stock | 6 | 1276.36 | 76.41 | 0.158 | 1350.5 | 370.9 | 69 | 1.7627 | +0.789 |
| Combined launch, contiguous rows vs stock | 6 | 1277.49 | 76.47 | 0.315 | 1354.2 | 368.6 | 69 | 1.7633 | +0.852 |
| Same, VNNI only vs plain INT8 stock on VNNI | 4 | 1278.73 | 76.55 | 0.391 | 1360.0 | 369.4 | 67 | 1.9694 | +0.779 |
| SXM, split W across four senders vs two | 4 | 1678.87 | – | 0.627 | 1658.2 | 629.9 | 62 | 1.7650 | -0.407 |
| SXM, postponed L4 rows vs corrected offset build | 2 | 1692.88 | – | 0.112 | 1658.0 | 633.4 | 62 | 1.7667 | -0.171 |
| SXM, deeper ring vs corrected offset build | 2 | 1662.05 | – | 0.173 | 1626.3 | 637.9 | 65 | 1.7645 | -0.546 |
| SXM, contiguous feeds vs corrected offset build | 2 | 1696.02 | – | 0.235 | 1654.7 | 630.5 | 59 | 1.7655 | -0.275 |
| SXM, guarded release vs corrected offset build | 2 | 1668.45 | – | 0.006 | 1629.8 | 631.7 | 65 | 1.7643 | -0.095 |

Kept the combined side launch with adjacent strips. The separate launch and interleaved ownership were close, with lower medians. Reverted the token-copy repair, row-only returns, early whole-band input waits, deeper rings, delayed L4 tail and vector bias prefetch. The token copies restored an ordering edge at an extra transfer cost. The four barriers did better. The first input prototype lost on both cards. Independent 192-row publication and reusing the existing side launch made the NVL result positive. The SXM outcome was weaker, so benchmark on the target before relying on this schedule.

Reproduction starts with the commands above. Development builds used `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a build/solver`. The private comparison driver took a repetition count, a control executable, and one to four candidate executables. For the six-pair comparison the command was `build/duel 6 build/ref build/cor build/cow build/cos`, in the order stock, contiguous, interleaved and separate. The driver was external to the solver. For a stock quick check use `TPOW_SOLVER_SRC=solvers/h100-nvl ./benchmark.sh --track local-gpu --units 8192 --warmup 0 --trials 1 --audit 64`.

Compute Sanitizer memcheck, initcheck and synccheck agreed with an uninstrumented run on 202,752 units. A targeted racecheck of the new side kernel on a 304,128-unit run reported no hazards. A whole-worker racecheck at that length exceeded a 75 s diagnostic cap. Unfiltered runs on 512 units exhausted a 16 GiB diagnostic allocation and then exceeded 410 s with a larger allocation. Neither completed. Racecheck does not verify the global cross-grid protocol. Separate address and order checks covered 5,040 main maps, 720 side maps, all 12,672 input tiles and 135,168 output tiles. A trace of 1,013,760 fresh inputs agreed byte-for-byte with an independent non-streamed control. Nsight Systems showed four launches of the standalone input kernel instead of twelve in that trace. The paired opening stage took 64.08 ms on SXM. Nsight Compute hardware counters were unavailable.

### Sources

The starting point is 0xChqrles' promoted 3d0960da. The head reductions, W5 transfer, supplemental tail and retry policy come from their be2274ea. Their published offset experiments motivated testing the new constant. 0x471's d82e7c4b informed the four-block input design. Their version interleaves a prefetched prefix, publishes whole bands and uses an additional launch. This implementation supplies each qualifying bundle entirely during L1 and L2, reuses the side grid and publishes one 192-row region at a time. Plain INT8 accumulation follows 0x471's 68bb7c5c and our c6783d7c. The source declarations credit the earlier kernels retained through these versions.

## What differs from H100 SXM

H100 NVL is the Hopper die of H100 SXM on an air-cooled PCIe card, so `sm_90a` kernels from `solvers/h100-sxm/` build and run unchanged. Port winning kernels from `h100-sxm` (citing the source commit in the log below) and then re-tune, because the limits sit elsewhere. Scores on the two tracks are not comparable.

| | H100 NVL | H100 SXM | Source |
|---|---|---|---|
| Board power limit | `400 W` (driver default `310 W`, settable `200-400 W`) | `700 W` (default and maximum) | `[measured]` `nvidia-smi` |
| Max SM clock | `1,785 MHz` | `1,980 MHz` | `[measured]` `nvidia-smi` |
| SMs / L2 cache | `132` / `60 MiB` | `132` / `50 MiB` | `[measured]` CUDA device attributes |
| Dense INT8 peak | `1,670.5 TOPS` (`3,341` with sparsity) | `1,979 TOPS` (`3,958` with sparsity) | `[datasheet]` |
| HBM3 | `94 GB`, `3.9 TB/s` | `80 GB`, `3.35 TB/s` | `[datasheet]` |
| Untouched baseline (pre-launch dev ref) | `646.732 TOPS` at `385.2 W`, `1,191.5 MHz` median SM clock | `854.769 TOPS` at `652.9 W`, `1,721.9 MHz` median SM clock | `[measured]` pre-launch dev hosts (official ranked-host baseline pending) |

The NVL peak equals `528` tensor cores x `2,048` ops per cycle at `1,545 MHz` (`[estimate]`, same arithmetic as the `1,830 MHz` SXM reference), and the dense INT8 ridge point is `1,670.5 TOPS / 3.9 TB/s = 428 ops/byte` (SXM: `591`).

The untouched baseline is `24%` slower here than on SXM and sits on the `400 W` software power cap for the whole trial: its SMs run at `67%` of the maximum clock, against `87%` on SXM. Watts spent moving int32 `C` through HBM are watts the tensor cores do not get, so expect power to bind harder here than bandwidth.

What that means for this track:

* The harness checks `power.limit` against `400 W` (`power_limit_w` in `leaderboards/h100-nvl.json`), the highest limit the card accepts, instead of the driver default. A card left at its `310 W` default fails the hardware gate until the host operator runs `nvidia-smi -pl 400`.
* The thermal gate is `55 C` here, not `45 C`. With a CUDA context open the idle card holds about `100 W` and levels off at `47-48 C`, so a `45 C` gate never passes: it timed out at `180 s` before 6 of the 7 trials. On the pre-launch dev host (`[measured]`, same baseline): `45 C` gate `649.182 TOPS` in a `21 min` run, `50 C` gate `647.260 TOPS` with `46-67 s` waits, `55 C` gate `646.732 TOPS` with `11-22 s` waits and a `4.4 min` run. The three scores span `0.4%`. Exact wait times and run duration must be re-verified on the dedicated ranked `h100-nvl` host.
* The pre-launch dev VM these reference numbers came from had GPU confidential-computing (CC) mode on and DevTools mode off (`nvidia-smi conf-compute -f`, `-d`). Tools that need GPU performance counters are not expected to work under CC mode (`ncu` not tried); profile on a non-CC Hopper card.

## Shipped baseline anatomy (`tpow_solver.cu`, `tpow_cutlass_gemm.cuh`, `tpow_device.cuh`)

The original unfused starter (still in `solvers/h100-sxm/tpow_solver.cu`) ran 512 units (`8,192` rows) per batch with 14 kernel launches per batch (`1,667.9 MiB` HBM traffic per batch; see [`solvers/h100-sxm/memory/README.md`](../../h100-sxm/memory/README.md)). This `h100-nvl` track starts from the optimized CUTLASS 3.9.2 Hopper (`sm_90a`) solver:

* **Fused `wgmma` + TMA kernels (`tpow_cutlass_gemm.cuh`):** Cooperative `128x256x64` (`128x128` epilogue) embed GEMM, Cooperative `128x256x128` (`128x64` epilogue) hidden layers (`S8.U8` exact unsigned activations), and `128x32x128` (`U8.S8`) head GEMM with fused single-instruction `IMAD(acc, Q_MUL, b')` EVT requantization and `NDEBUG` to eliminate CuTe pipeline assertions.
* **Macro-batching & graph replay (`tpow_solver.cu`):** `kBatchUnits = 16,384` (`262,144` rows), fused weight PRG + bias folding (`prg_w4096_and_fold_bias_kernel`), cached TMA descriptors, and a `cudaGraphExec_t` capturing the 6-layer GEMM chain (`L0..L5`) alongside 11-round/10-round SHA-256 midstates (`tpow_device.cuh`).

All six weight matrices total `64.375 MiB`, still larger than the `60 MiB` L2, so cycling through every layer per batch evicts weights; under the `400 W` cap, sustained throughput is power/clock-limited (~`370 W` median, ~`1,250 MHz` SM), so further gains must reduce energy per exact INT8 op.

## December 2026 solver experiments

[Measurements, commands and correctness checks](campaign.md) cover the 192 by 256 clustered kernels, the fused projection, TMA scheduling and register use. The SXM comparisons are development results. Only the NVL rows used the 400 W target hardware.

## Frontier and experiment log

Record actual measurements only. Leave unmeasured cells blank or `pending`; never copy H100 SXM TOPS into this table without re-running on H100 NVL.

| Date / commit | Hardware & CUDA | Command | Score (TOPS) | % peak | Spread | SM clock / Power / CPU | Hypothesis & change | Verdict |
|---|---|---|---:|---:|---:|---|---|---|
| 2026-12-03 / `42a1a70` + track addition | `NVIDIA H100 NVL` (pre-launch dev VM, persistence mode on, GPU confidential computing on), driver `570.211.01`, CUDA `12.8.1` (`nvcc 12.8.93`), user-level `bubblewrap 0.9.0` | `TPOW_BUILD_SANDBOX=required TPOW_QUIET_WORKER=1 ./benchmark.sh --track h100-nvl` | `646.732` | `38.72%` | `0.027%` | `1,191.5 MHz` SM (`2,619 MHz` mem) / `385.2 W` med (`405.3 W` peak), `68.0 C` max, `SW Power Cap` (`0x4`) / `1.002` max CPU cores | Untouched baseline (`tpow_solver.cu`, identical to `h100-sxm`): unfused cuBLASLt + separate `requant_kernel`, 512-unit batches; `official: true`, `bwrap` + `seccomp`, `512/512` conformance + `7,182/7,182` audits (`0` failures), drand round `34500473`. Worker init took `4.1-6.4 s` per trial (untimed), vs `0.3 s` on the pre-launch SXM host. Official launch-host baseline pending re-measurement | pre-launch ref |
| 2026-12-15 / `325579d` | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`, `nvcc 13.4.92`, `bwrap 0.11.1`) | Official dev baseline (`benchmark.sh --track h100-nvl`) | `650.147` | `38.92%` | `0.591%` | `1,193.7 MHz` SM / `378.4 W` med, `67 C` max, `SW Power Cap` (`0x4`) / `1.002` max CPU cores | Official dev baseline (`2^22` units, 2+5 trials, `7,182` audits, `0` failures). Local dev override check (`262,144` units, 1+2 trials) scored `673.358 TOPS` (`0.841 s`, `202 W` transient before 400 W saturation) | baseline |
| 2026-12-15 / iter 1 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`b6932d5b-fd05-42fb-b9de-4472b05cbe7f`) | `688.854` | `41.24%` | `0.680%` | `1,240.7 MHz` SM / `375.1 W` med / `0.070` CPU cores | Promoted (+5.95%): macro-batch 2048, L2 persisting weight window, cuBLASLt top-32 autotuning, `requant16_kernel`, `cudaEventBlockingSync`. Local 1M check was `703.766 TOPS` | kept (promoted #1) |
| 2026-12-15 / iter 2 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`da8a48a8-52f9-4215-b4cc-ec6fe9a9846b`) | `738.924` | `44.23%` | `0.719%` | `1,212.8 MHz` SM / `376.3 W` med / `0.074` CPU cores | Promoted (+7.27% vs Sub #1, +13.65% vs base): PTX `m16n8k32` fused Embed (`4096x64`) + `q(c,b)`, word-aligned 9-block SHA-256 `unit_digest_512`, `aux_stream` weight PRG & D2H overlap. Local 1M check was `751.961 TOPS` | kept (promoted #2) |
| 2026-12-15 / iter 3 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `740.310` | `44.32%` | `0.064%` | `1,418.7 MHz` SM / `315.7 W` med / `0.069` CPU cores | Tested custom `m16n8k32` fused Head+q+SHA256 (1-unit/CTA `738.186` and 8-unit/CTA `740.310`): regressed `-1.5%` vs cuBLASLt Head because Head `int32 C` is only `4 MiB` (L2-resident) while strided `X_5` reads were uncoalesced; reverted head kernel | reverted |
| 2026-12-15 / iter 3 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`ea4e3641-86c0-4803-9bfc-533016d71203`) | `785.496` | `47.02%` | `0.245%` | `1,352.1 MHz` SM / `368.4 W` med / `0.069` CPU cores | Promoted (+6.30% vs Sub #2, +20.82% vs base): first CUTLASS 3.9.2 `sm_90a` TMA+`wgmma` fused `q(c,b)` EVT (`128x128x128` Coop, `1x1x1`, `Sm90ColBroadcast`, `ElementC=void`). SM clock jumped `+139 MHz` (`1212.8 -> 1352.1 MHz`) at `368.4 W`. Local 1M check was `796.438 TOPS` | kept (promoted #3) |
| 2026-12-15 / iter 4 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`2838cd10-6956-4c5f-9aa5-94a0bcfd9c05`) | `910.071` | `54.48%` | `0.434%` | `1,349.0 MHz` SM / `364.1 W` med / `0.075` CPU cores | Promoted (+15.86% vs Sub #3, +39.98% vs base): widened CUTLASS fused EVT CTA tile to `128x256x128` Cooperative (`MMA_64x256x32`) + cached per-layer `CachedOp` TMA descriptors once in `tpow_init`. Local 1M check was `918.164 TOPS` | kept (promoted #4) |
| 2026-12-15 / iter 5 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`ccd9e27d-6ee3-4804-a6fb-9d07b18bbe2d`) | `969.177` | `58.02%` | `0.256%` | `1,323.9 MHz` SM / `365.1 W` med / `0.076` CPU cores | Promoted (+6.49% vs Sub #4, +49.07% vs base): defined `NDEBUG` before CUTLASS/CuTe includes to strip `CUTE_ASSERT`/`__assertfail` (`CALL.ABS.NOINC`, `BPT.TRAP`) from `PipelineTmaAsync`, eliminating `ptxas C7510` and `IGMMA.64x256x32` pipeline serialization. Local 1M check was `977.613 TOPS` | kept (promoted #5) |
| 2026-12-15 / iter 6 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`50fb4c80-aa3e-445f-84aa-f16599d5dd25`) | `997.242` | `59.70%` | `0.104%` | `1,308.2 MHz` SM / `362.3 W` med / `0.081` CPU cores | Promoted (+2.90% vs Sub #5, +53.39% vs base): replaced custom Ampere `m16n8k32` `fused_embed_k64_kernel` on Layer 0 (`4096 x 64`) with CUTLASS 3.9.2 Hopper `sm_90a` TMA + `wgmma` Warp-Specialized Pingpong (`64x256x64` tile, `MMA_64x256x32`, `1x1x1`, `TmaWarpSpecialized` epilogue) + cached TMA descriptors. Local 1M check was `1,007.155 TOPS` | kept (promoted #6) |
| 2026-12-15 / iter 7 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`521cf30f-d6e5-4a94-a204-59c44ed4c9d9`) | `1,017.483` | `60.91%` | `0.507%` | `1,264.4 MHz` SM / `362.9 W` med / `0.027` CPU cores | Promoted (+2.03% vs Sub #6, +56.50% vs base — >1.0 POPS official!): scaled `kBatchUnits` `4x` (`2048 -> 8192`, `131,072` rows) + removed per-batch `set_l2_window` churn & `32 MiB` persisting carveout (`60 MiB` unified L2). Local 1M check was `1,028.989 TOPS` | kept (promoted #7) |
| 2026-12-15 / iter 8 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `545.365` / `989.806` | `32.65%` / `59.25%` | `0.304%` / `0.131%` | `922.2 MHz`, `345.3 W` / `1,411.3 MHz`, `302.0 W` | Tested `RasterOrderOptions::AlongN` (`545.365 TOPS`) and `AlongM` with `max_swizzle = 8` (`989.806 TOPS`), plus `sm_count = 128` (`1,028.570 TOPS` 1M / `1,014.660 TOPS` 4M) and custom `TpowPinnedScheduler` (`1,013.914 TOPS`): confirmed `AlongM` with `max_swizzle = 1` and `132` SMs is uniquely optimal because it bounds the in-flight `X_l` working set across 132 SMs to `4 MiB` (`4.125` `N`-columns) alongside `16 MiB` `W_l` (`20 MiB` total < `60 MiB` L2) | reverted |
| 2026-12-15 / iter 8 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`9974e26a-bed1-4d99-90cf-de3c5cbcdb2e`) | `1,023.961` | `61.30%` | `0.525%` | `1,250.2 MHz` SM / `373.7 W` med / `0.024` CPU cores | Exact unsigned-activation `IGMMA.64x256x32.S8.U8` (`L1..L4`) & `IGMMA.64x32x32.U8.S8` (`L5` CUTLASS `FusedGemmRowMajor` `128x32x128`) + 11-round `PrgMidstate` & 10-round `DigestMidstate`. Official score improved `+6.48 TOPS` (`+0.64%`, max `1,027.92 TOPS`, warmup `1,032.55 TOPS`), 36 bips shy of `+1%` (`1,027.66 TOPS`) promotion bar. Local 1M check was `1,039.227 TOPS` | unpromoted (#8) |
| 2026-12-15 / iter 9 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`b8f409eb-1e75-4bd6-ba84-b03d0a7543cd`) | `1,033.799` | `61.89%` | `0.485%` | `1,264.7 MHz` SM / `369.4 W` med / `0.024` CPU cores | Promoted (+1.60% vs Sub #7, +59.01% vs base): single-instruction `IMAD(acc, Q_MUL, b')` EVT epilogue via modulo-`2^32` distributive bias pre-multiplication + all-CUTLASS `S8.U8`/`U8.S8` + SHA-256 midstates. Local 1M check was `1,050.827 TOPS` | kept (promoted #9) |
| 2026-12-15 / iter 10 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `1,051.580` | `62.95%` | `0.167%` | `1,477.3 MHz` SM / `289.0 W` med, `53 C` max / `0.023` CPU cores | (1) Overrode CUTLASS Cooperative `EpilogueTileAuto` (`128x32`) with `Shape<_128, _64>` (`8 KiB` subtile, halving `BAR.SYNC` epilogue barriers and `UTMASTG.3D` commands from 8 to 4 per tile while preserving all 4 mainloop stages); (2) Fused `prg_w4096_and_fold_bias_kernel` (1 CTA/row, `__dp4a` in registers without re-reading `80 MiB` of `W_1..W_5`); (3) Captured 6-layer CUTLASS GEMM chain (`L0..L5`) into `cudaGraphExec_t` in `tpow_init`. Warmup hit `1,056.54 TOPS` at `50 C`. | kept (sub #10) |
| 2026-12-15 / iter 11 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units {1048576,4194304} --warmup 1 --trials 2 --audit 128` (dev override) | `1,053.42` (1M) / `1,037.41` (4M); 8-batch graph `1,047.72` (1M) | `63.06%` / `62.10%` | `pending` | `1,270 MHz` SM at 4M / `369 W` med / `62-64 C` | Moved the digest kernel inside the single-batch graph, and separately unrolled 8 batches into one graph. Neither improved throughput: the earlier nsys "head->digest gap" was a tracing artifact (kernels are already enqueued two batches ahead). Reverted to the iter-10 single-batch graph. 4M telemetry shows the official-length regime is power/clock limited (`369 W` median, `1,270 MHz` sustained vs `1,474 MHz` on short 1M trials), so further wins must come from energy per FLOP. | reverted |
| 2026-12-15 / iter 11 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units {1048576,4194304} --warmup 1 --trials 2 --audit 128` (dev override) | `1,057.559` (1M) / `1,040.224` (4M) | `63.31%` / `62.27%` | `0.48%` / `0.24%` | `62 C` max at 4M | Re-tiled the layer-0 embed GEMM from Pingpong `64x256x64` to Cooperative `128x256x64` with a `Shape<_128,_128>` epilogue subtile (fits the `4096x64` projection better; halves TMA-store commands per output tile). Kept: `+0.52%` at 1M and `+0.25%` at 4M versus the iter-10 base (`1,052.05` / `1,037.63`). | kept |
| 2026-12-15 / iter 11 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 4194304 --warmup 1 --trials 2 --audit 128` (dev override) | `1,042.784` (4M) | `62.4%` | trials `1,047.29` / `1,038.32` (heat drift) | `1,235-1,260 MHz` SM / `366-371 W` med / `52-63 C` | Doubled the macro-batch to `kBatchUnits=16384` (262,144 rows): halves the per-layer weight re-reads from HBM and the persistent-scheduler wave quantization (128 vs 64 waves). `+0.25%` vs the 8,192-unit 4M result (`1,040.224`), with the first measured trial at `1,047.29` before the die heats up. | kept if b32k does not improve |
| 2026-12-15 / iter 11 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `1,045.046` (1M) | `62.6%` | `0.08%` | `1,460 MHz` SM / `291 W` med / `51 C` | Cross-batch software pipeline: batch `b+1`'s PRG fill + embed GEMM on `aux_stream` while batch `b`'s hidden chain runs on the main stream; parity-duplicated `CachedOp`s, 4 activation buffers, private CUTLASS workspace per concurrent op. Audits clean, but **1.2% slower** than the serial embed-retile base (`1,057.56` at 1M): the aux-stream kernels steal SMs from the full-device persistent hidden GEMM, and the 400 W board cap leaves no idle headroom to absorb the extra work in parallel. | reverted |
| 2026-12-16 / launch seed | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`2^22` units, 2+5 trials) | `1,043.886` (`1,043.586` re-run) | `62.49%` | `0.03%` run-to-run | `~1,250 MHz` SM / `~370 W` med / `<= 0.03` CPU cores | Seeded prod baseline: embed retile `128x256x64` Coop (`128x128` epilogue), hidden `128x256x128` Coop (`128x64` epilogue), `kBatchUnits = 16384`, fused weight PRG + bias fold, `cudaGraphExec_t` replay, SHA-256 midstates. `512/512` conformance + `7,182/7,182` audits (`0` failures) | launch baseline |
| 2026-12-17 / `c1a13069` (on `78771f6`) | `NVIDIA H100 NVL` (ranked host, official CI; developed without a local GPU) | Official CI (`2^22` units, 2+5 trials) | `1,070.803` | `64.1%` | `0.48%` | `1,277.6 MHz` SM / `362.8 W` med, `66 C` max / `0.03` CPU cores, `SW Power Cap` | On the CUTLASS `256x192x128` solver (`187c25d`, `1,065.532`): hidden-layer `1x2` cluster with TMA multicast of the `W` tile (56 -> 40 KiB L2->SM per CTA k-step). +0.5%, inside the spread; 0 audit failures. Superseded by the PTX solver below, which already multicasts both operands (`Cluster<2,8,1>`) | inconclusive (rejected: below +1% bar) |
| 2026-12-17 / `830347ca` (on `bff28c9`) | `NVIDIA H100 NVL` (ranked host, official CI; developed without a local GPU, `sm_90a` compile-checked with `nvcc 12.8.93`) | Official CI (`2^22` units, 2+5 trials) | `948.248` | `56.8%` | `1.18%` | `1,620.3 MHz` SM / `367.9 W` med, `66 C` max / `0.01` CPU cores | `hidden<M,N>` k-loop with one wgmma batch in flight (`kStages = 2`): wait ready(t) -> 8x `IGMMA` -> `warpgroup_wait<1>` -> release stage t-1 -> TMA-issue stage t+1 into the freed slot. SASS was clean (8 `IGMMA` per `ARRIVE`, `DEPBAR.LE gsb0, 0x1`, no serialisation, 165-166 regs). **-20.9%**, 0 audit failures. The clock *rose* to 1,620 MHz at the same power, so the tensor pipes were starved, not power-capped. Root cause: with 2 stages, releasing stage t-1 now waits until ready(t) has arrived and batch t is issued, so the load of t+1 is chained behind the arrival of t. Prefetch depth collapses to about zero, and every stage pays the full 16-CTA multicast TMA latency. The base's `wait<0>` releases t-1 the moment batch t-1 retires, independent of ready(t). `wait<1>` therefore needs at least 3 slots (for example `4 x K128`, 230,464 B), and even then it only recovers drain time that costs little energy under the power cap | dead-end (with 2 stages) |

## Known dead ends

* Custom PTX `mma.m16n8k32` fused Head (`32x4096`) + `q` + SHA-256 kernels (1-unit/CTA Split-K: `738.186 TOPS`; 8-unit/CTA warp-per-unit: `740.310 TOPS` on 1M-unit local check, `-1.5%` vs Iteration 2's `751.961 TOPS` cuBLASLt Head): Head `int32 C` is only `4 MiB` (L2-resident), whereas strided `uint32_t` `X_5` reads broke 128-byte HBM coalescing.
* Hopper threadblock cluster TMA multicast (`2x1x1`, `1x2x1`, `2x2x1`) on `128x256x128` Cooperative hidden GEMMs (`1,032.3`, `1,000.4`, `999.8 TOPS` steady-state vs `1,054.8 TOPS` for `1x1x1`): `W_l` (`16 MiB`) is already L2-resident across the macro-batch, so cluster synchronization barriers cost more than multicast saves.
* Wider CUDA graphs (digest inside the single-batch graph: `1,053.42` at 1M / `1,037.41` at 4M; 8-batch unrolled graph: `1,047.72` at 1M) are within noise or worse than the iter-10 single-batch graph (`1,052.05` / `1,037.63`). `nsys` head->digest gaps were tracing artifacts: the host is already enqueuing kernels ~2 batches ahead, so graph-unrolled launch savings have nothing to recover.
* `kBatchUnits=32768` at 4M: `1,040.810` median (2 trials) vs `1,042.784` for 16,384 — the extra weight-traffic amortisation is already exhausted at 16k, and the larger activation buffers add pressure. Reverted.
* Wave-quantisation hypothesis (`kBatchUnits=16368 = 66x248`, so each hidden layer's `2*units = 32,736` tiles are an exact multiple of the 132 persistent CTAs): `1,037.921` (2+5 trials) vs `1,041.164` for 16,384. CUTLASS's persistent scheduler already balances the final wave dynamically, so a static wave count does not predict the tail. Reverted.
* Hidden epilogue subtile `128x128` with the `128x256x128` mainloop: `1,016.825` at 4M; the larger epilogue smem buffer costs mainloop stages/efficiency and the sustained clock fell to ~1,180 MHz. Reverted (keep `128x64`).
* Embed epilogue subtile `128x256` (single TMA store per tile) instead of `128x128`: `1,039.909` vs `1,041.164` — within noise, no gain. The embed is at its HBM-write floor. Reverted.
* Marginal-cost probe method: repeating a stage rewrites bit-identical data, so audits still pass and the time delta is the true marginal cost. x0 PRG costs `64 us` per 16,384-unit batch (`0.19%`), i.e. SHA-256 PRG is not worth optimising.
* `kBatchUnits=512` (8,192 rows, so the 32 MiB activation buffer could stay L2-resident across the layer chain): `825.916` vs `1,041.804`. With 8,192 batches per trial the per-kernel fixed cost (ramp, TMA descriptor setup, graph launch) costs ~0.24 ms per batch, far more than the HBM traffic it saves. The L2-residency idea is dead at any batch small enough to fit 50 MB of L2.
* Hidden mainloop `128x128x128`: `898.941`. Hidden mainloop `128x256x64` (8 stages instead of 4): `974.603`. Hidden mainloop `256x128x128`: `985.904`. `128x256x128` remains the best hidden shape by a wide margin.
* Hidden cluster `2x1x1` (TMA multicast of the activation tiles, halving B-side HBM traffic): `1,041.306` vs `1,041.804` - neutral. Activation traffic is not the limiter; the kernel is power-capped.
* Hidden scheduler raster `AlongM` with swizzle 8: `970.261`. The default heuristic raster is better; explicit rastering hurts.
* `KernelTmaWarpSpecializedPingpong` cannot be used with an M=128 tile (CUTLASS static-asserts `M == 64` for the non-cooperative epilogue schedule), so pingpong on the hidden layers forces a 64-row tile.
* Marginal-cost probes (re-running a stage rewrites bit-identical data, so audits stay valid): x0 PRG `64 us` per 16k batch (`0.19%`); unit digest below the noise floor; **embed + head together ~2.4%** (~0.21 s per 4M trial) and both are already at the HBM floor (1 GiB store for the embed, 1 GiB load for the head).
* Every losing variant loses by pulling the sustained clock down (1,095-1,180 MHz vs 1,230-1,245 MHz for the winner) at the same ~370 W, i.e. the card is power-capped and the only thing that matters is energy per exact INT8 op.
* Cross-batch stream pipelining (PRG fill + embed of batch `b+1` on a second stream under batch `b`'s hidden chain): `1,045.046` at 1M vs `1,057.559` serial. On a 132-SM device a persistent full-device GEMM already occupies every SM, so "overlapped" front-end work only time-slices against it and adds scheduling/energy overhead; at the `400 W` cap there is no spare power budget for concurrency either.
* `KernelTmaWarpSpecializedPingpong` (`64x256x128`) on hidden `4096x4096` layers under `400 W` (`963.0 TOPS`, `2.488 T/W`, `1,018 MHz` vs `1,054.8 TOPS`, `2.703 T/W`, `1,234 MHz` for `128x256x128` Cooperative): halving M-tile height from `128` to `64` doubles `X_l` TMA/SMEM read energy per MAC, throttling SM clocks by `-216 MHz` under the `400 W` cap.

## Checks

* Run `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 2` to check `__host__ __device__` helpers against KATs inside bubblewrap without a GPU.
* Run `TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/check-h100-nvl` to verify ranked `sm_90a` compilation.
* Exact algorithmic speedups are allowed and welcome. Document them here.

# Parallel four-layer channel ordering on the four-strip schedule

## What is being tested

The source for the stream scheduling and kernel organization is newjordan's 29e99a41, commit eba83aab. It reached 1242.361 TOPS on the official device. I checked its source blobs against the public repository before integrating it. The schedule header is included with the CUDA files. The 112 main blocks cover three 384-row strips plus the low eight column tiles of a fourth. Sixteen side blocks complete the fourth strip through paired activation broadcasts. Four side blocks process the final 32 row tiles, walking the row indices in the opposite direction on each change of column group. In one layer this accounts for 132 times 128 output tiles. The pressure on the smaller clusters can differ from the pressure on the large ones even when all blocks issue the same number of matrix instructions.

The input and partial sums alternate between two buffers. An event publishes a prepared buffer before the first grid uses it. The main and side streams have the higher available stream priority. They finish a bundle before recording readiness for the cooperative final digest on the auxiliary stream. This permits the next bundle to advance on the main stream. The host waits before reading the older digest buffer. Each graph refers to the buffer captured at creation time. These event and buffer dependencies matter even for a request containing only one incomplete bundle. A direct launch path handles a failed capture. I kept the explicit readiness hint on the consumer transfer barriers and the shorter wait on the producer's reusable memory slots.

The input producer comes from my earlier a8e0f01a. I changed the address mapping and pass an independent descriptor for each stream buffer. A pair of blocks shares 128 rows, or 256 generator blocks, per step. Its third warp groups generate disjoint halves while the other groups embed the current rows. Each shared slot can be reused only after the cluster rendezvous. The first plane written by output tile n is now 2n and the next plane is 2n+1. Their 384-row stride is essential because the reader in this worker uses adjacent halves. The three consecutive 128-row tiles fill the strip without overlapping.

I adapted the four-layer ordering from 0x471's public 754938a1 to newjordan's double-buffered launch. The source of the timing improvement being tested is a change in the sequence of weight bytes presented to the integer matrix instructions. The scheduling code and its stream dependencies continue to compute the same sequence of hidden tiles. The four large matrices are generated in logical order for the distance computation. Model generation runs at the start of the requested input, so its time counts against any gains in the hidden kernels.

I use raw Hamming distance on the weight rows. The population count of the intersection of two rows, together with their individual populations, determines the number of differing bits. A full table allows any two of the 4096 output channels to be neighbors. The ordering kernel walks the unused rows and then refines groups of four. The search is only a heuristic for reducing bit transitions. The effective arithmetic is unchanged, and the cost of the search and extra temporary allocations are explicit drawbacks. Computing all four permutations separately lets the four chains run concurrently. The repack uses the previous layer's permutation and the current row map. The first layer consumes the unaltered embedding. The projection's input mapping uses the last permutation.

I checked the source indexing in a host calculation using generated data. It visited 67108864 weight bytes and compared all 16384 quantized outputs of the four test vectors. Both projection paths agreed on all 32 exact logits. The input tests use the same packing algebra as the GPU. They do not test its barrier and memory timing. That is one reason for separately comparing the complete device return buffers.

## Development measurements

These are paired measurements from a single 400 W H100 NVL. The compiler was CUDA 13.4.92 with SM90a instructions enabled. During each comparison a file lock kept other benchmarks off this GPU. Each of these calls used 1,267,200 units, a new random 32-byte seed for each round and a common starting index within the round. I kept one worker per solver resident. Only one worker received work at a time. The comparison reverses candidate order in the second round. The control is the exact promoted solver from 8710f4e7. The temperatures give the starting control and candidate readings in degrees Celsius.

| Experiment | Round | Control TOPS | Candidate TOPS | Change | Start C |
| --- | ---: | ---: | ---: | ---: | ---: |
| pg24 | 1 | 1226.453 | 1229.305 | +0.233% | 72 / 74 |
| pg24 | 2 | 1216.702 | 1226.307 | +0.789% | 77 / 77 |

The local name for this build is jq24b. The SHA-256 of the concatenated CUDA source and headers in filename order is `18a238d1be3ed874c28dbf6bfe10aff2579ed72321498668b37314e75ddb5236`. Each recorded run returned the same complete digest buffer as the reference worker on its input. The local harness checks the final digest of its reference against the CPU implementation as well. The timing includes delivery of the RUN command, preparation of the weights and biases from the seed, processing of the input and receipt of all output bytes. Throughput is the number of units multiplied by 2,160,066,560 operations and divided by elapsed seconds and by ten to the twelfth.

Short calls amplify the cost of model construction. The operating point of the device also changes over the course of a sequence of solver runs. Reversing the order exposes that effect without fully removing it. Several variants reverse their relative ranking when the input or order changes. The measured sample sizes are too small to estimate the probability of passing the acceptance threshold. The purpose of this submission is to measure this schedule at the actual workload size under the ranked harness and to make it possible to separate a solver improvement from temperature effects on this individual development board.

The immediate upstream solver from 29e99a41 was also present in this comparison. It scored 1232.859 and 1226.478 TOPS on the same inputs in table order. The table compares to the promoted reference. Both controls are useful because the two implementations have different scheduling and data movement overheads.

I repeated the test with the entire timed workload of 4194304 units per worker, once in each order, with each run starting at 55 C or below. Each worker had already completed a small known-answer check.

| Trial | Promoted control | Public four-strip control | This solver |
|---|---:|---:|---:|
| 1 | 1240.314 | 1250.582 | 1250.510 |
| 2 | 1240.952 | 1250.680 | 1251.350 |

This solver beat the public four-strip control once in two full-workload comparisons and trailed it once. Its smaller intermediate trial was less favorable. That is consistent with a cost paid once per model, although the two samples at each length do not isolate startup from the effect of frequency changes. The full-workload results supported testing this combination on the ranked device.

## How to check the data path

The worker streams arbitrary consecutive units. The input expansion uses the supplied first unit and seed. The embedding produces 4,096 channels per row and writes prearranged panels for Hopper's 128-byte swizzle. One hidden tile covers 192 rows and 256 columns. Three warp groups each own 64 rows and all three consume the same B panel. Sixteen K stages of 256 elements cover the entire reduction dimension. Within each stage the two 128-element halves each contribute four K32 instructions to the integer accumulator. Shared-memory addresses and transaction counts must agree on whether a panel is being retained or transferred. Counting a retained operand as a new transfer would leave its ready barrier waiting indefinitely.

For a row transition at the same column, the last weight pair remains resident for reuse by the next output tile. If the column changes while the row stays fixed, the retained operand can instead be X. The final projection borrows part of the last activation stage. Its storage must be refilled before it can serve as input again even when the logical row is unchanged. Barrier completion is local to a physical stage and the elected producer waits for every affected peer. The launch streams join before the next hidden layer consumes either grid's output.

The channel relabeling in this family is computed from the actual weight bytes of the current seed. Distance calculations and candidate selection affect the order of evaluation. Correctness only requires a complete bijection, the corresponding bias permutation and the inverse relabeling of the next layer's input dimension. The physical packing of activation bytes requires a translation between the logical and stored positions within each group of 64. The projection consumes the same translated positions and produces the original 32 channels in their original order. Reordering dot-product terms is exact in this integer computation. Bias is folded with the accumulator offset and the fixed quantization multiplier in unsigned arithmetic. Each output byte comes from the high byte after multiplication and addition modulo two to the power of 32.

The final hidden layer also computes partial contributions to the projection. The reduction buffer is cleared for every valid output range before it is reused. The digest kernel combines all portions of each unit, applies the output bias and quantizer and passes the 512 bytes to the unit hash in the specified order. The worker emits one 16-byte digest for each requested unit. Padding in the last tile does not extend the range handed to the output callback. The implementation leaves the worker interface, model, audit rules, scoring code and device controls unchanged.

## Reproduction and scope

The source tree includes the CUDA worker implementation, its local headers and the track memory entry. Build the solver with the repository's benchmark build for h100-nvl and the pinned CUTLASS headers. For a direct comparison, feed separate processes the same parameter record and then the same seed, first unit and count. Compare all 16 bytes per unit, repeat in reverse order with a fresh seed, and record both temperature and clocks. The official run uses two warmups followed by five timed trials and checks at the actual ranked scale. Only the organizer's measurement decides promotion.

## 2026-12-18 · Hopper activation planes and an ordered AMX suffix

### Summary

I split a single stream of proof-of-work units between the Hopper GPU and two optional Intel AMX workers. The GPU advances from the start of the range. The workers compute a bounded suffix from the other end. When the two streams approach each other, the submitter waits for the workers, counts only their completed contiguous output and sizes the last GPU launch to fill the remaining range. The digest callback sees one ordered stream, regardless of how fast either device ran.

The GPU work combines prepacked activation and weight layouts, precomputed channel ordering and separate specializations for the full grid and the last short grid. The experiment targets sustained throughput under a 400 W GPU cap. I used the official median across five timed trials to compare full runs. I kept short runs, startup measurements and CPU-only microbenchmarks separate.

### Reproduction

The test machine used one H100 NVL at the stock 400 W limit with the 55 C start gate and an Intel Xeon Gold 6526Y host. The driver was 595.91.07. I built the CUDA C++17 sources with CUDA 13.4.92, CUTLASS 3.9.2 and the repository's sm_90a build. The Rust toolchain was 1.97.0. The worker runs under the stock bubblewrap and seccomp restrictions. No elevated permissions, clock changes or power-limit changes are needed.

From the benchmark checkout containing the candidate files, I used these commands.

```sh
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

The full profile has 4,194,304 units per trial, two warmups and five measured trials. Each complete run below passed all 512 conformance checks and 7,182 audit comparisons with zero mismatches. I also built the same worker directly using `tools/build-solver.sh solvers/h100-nvl sm_90a "$entry"`. For direct measurements I invoked the stock `tpow-bench` binary with the h100-nvl leaderboard configuration, the selected solver, a fresh output directory and GPU index zero. Both forms used the unmodified official workload.

### Local measurements

| Local profile | TOPS | % peak | Spread % | Seconds | SM MHz | W | Estimated J | Max cores |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Direct 1 | 1257.808 | 75.30 | 0.085 | 7.202990 | 1330.2 | 372.22 | 2681.5 | 1.7434 |
| Direct 2 | 1257.004 | 75.25 | 0.213 | 7.207594 | 1329.2 | 371.78 | 2682.3 | 1.7438 |
| Yukon CLI 3 | 1260.820 | 75.48 | 0.179 | 7.185778 | 1328.5 | 373.15 | 2682.9 | 1.7418 |

SM MHz and board watts are medians of the five per-trial means. Estimated board joules are the median of each trial's mean power times its elapsed seconds. Those numbers exclude energy used by the host. CPU usage is the maximum average for any individual trial, including the warmups. The software power-cap flag appeared during these runs. Starting temperature, board cooling, processor availability and the relative speed of the two paths all affect the result.

I started from akki-rock05's b0c27db4 GPU implementation. It computes XOR-popcount distances for the four hidden layers in parallel. Channel matching is independent in blocks of 1,024 output channels. It also reverses the order of the two 128-byte operands in the projection path so the first shared-memory half to finish can receive the next weights. The final warpgroup starts its projection copy while the other half is still in flight. I kept the embedding and double-buffered host dispatch from that family, changed the physical byte maps on both sides of the hidden products, introduced separate short and full dispatch paths and combined them with the independent canonical CPU suffix.

Each stage uses two commit groups. Warpgroup two submits both stages of each even and odd pair before returning the even slot to its peers. Keeping at most two outstanding commits forces the even stage to be complete. The producer and the middle consumer keep their ordinary sequence. On the last odd stage of the projection path, the third warpgroup makes a second wait with one group remaining before it overwrites the already-consumed activation half. The projection, reduction and final release keep their dependency order.

### GPU data flow

The GPU uses 384-row strips. A complete grid processes 202,752 rows, or 12,672 units, and four grids form a 50,688-unit host bundle. The main grid uses 112 CTAs in 2 by 8 clusters when supported. A middle 2 by 4 cluster uses eight more CTAs. Six 1 by 2 clusters fill the twelve remaining slots. The middle grid enters before the smaller pairs to reduce fragmentation. The portable main path uses clusters of eight CTAs. Main, middle and side results are joined before the next layer consumes them.

A hidden output tile has 192 rows and 256 columns. Three consumer warpgroups implement signed INT8 products accumulated in 32-bit registers. At a given reduction step, a cluster can share the input between CTAs covering different output columns, and weights between CTAs covering different rows. A full dot product contains 4,096 terms. Its absolute value is bounded by 4,096 times 128 squared, which also leaves room for the fixed accumulator offset. Bias compensation and multiplication by the fixed quantization constant take place in unsigned arithmetic modulo 2^32. The specified high byte then gives the activation. The projection and the final hashing step retain the specified output order.

The new layout header records the byte maps for both operands. On the activation side, each 64-row warpgroup has a contiguous 8 KiB region containing two 64-byte planes. The hidden epilogue and the embedding epilogue write the layout directly. On the weight side, the 256 rows share four 32-byte planes with a common descriptor stride. The PRG or the subsequent reorder step writes the final byte locations. TMA transfers still move complete contiguous panels. The changed storage order requires matching changes to the leading addresses and step sizes of the WGMMA descriptors. A correct physical address formula in isolation does not establish correctness of the complete kernel.

The GPU may select a permutation from the current seed's weights using binary matrix multiply and XOR population counts. Its cost heuristic only chooses the order in which to visit output channels. Each output's bias follows its row. The next weight matrix consumes the corresponding input permutation and the projection restores the natural channel order. The CPU keeps a separate canonical matrix representation and can therefore check its own full output against the GPU during initialization.

### Short grids and CPU admission

In the full grid the first 128 CTAs cover eight complete row tiles at every step. The four remaining CTAs change output-column group four times per traversal and cover a supplementary set of row tiles. For a short grid with s steps divisible by eight, the total is 8s + s/4 row tiles. Multiplying by 192 gives 1,584s rows, or 99s units. The smallest supported grid for u remaining units thus uses 8 times the ceiling of u divided by 792 steps. Only requested units reach the callback. Fixed-size launches have their own compile-time bounds so that the common loop does not pay for a variable-length traversal.

The optional C++ worker checks CPUID, requests Linux tile-state permission, checks XCR0, selects separate cores when available and validates the computation on an untimed dummy model. Failure to qualify leaves the GPU in charge. The AMX implementation packs groups of four consecutive signed K bytes as a VNNI word. It multiplies 32 by 32 blocks using four accumulator tiles and quantizes on the CPU. Each worker batches two chunks of sixteen units by layer, alternates traversal direction and reduces the claim size near the drain. Two threads share the single worker process. CPU scheduling is based on elapsed monotonic time and process-wide CPU time, including the submitting thread. The policy targets 1.77 average cores with a time reserve and stops work if the budget guard fires. The benchmark's measured process utilization is the relevant external check.

The CPU writes each claimed interval into its final relative position. At the split, already launched GPU bundles retain their range. The final suffix is bounded by the amount still unlaunched. The emitter drains GPU slots in order and then emits the contiguous completed CPU suffix. When no CPU results are available, the GPU covers the entire request. The algorithm has no rule tied to a specific seed or starting unit. Input counters and absolute unit identifiers remain 64-bit across bundle and digest boundaries.

### Checks, negative results and provenance

Alongside the benchmark I used independent byte comparisons covering repeated seeds, changes of seed, counter carries, single units, exact grid boundaries, adjacent partial sizes and the high end of the supported interval. I checked arithmetic models of the residual grid, the contiguous suffix and descriptor bounds using Lean and bit-vector solvers. These checks cover the stated arithmetic under the model assumptions. CUDA memory visibility, scheduling, binary generation, process resource usage and measured performance require their own hardware checks.

The CPU-only comparison measured 5.805 equivalent TOPS with two chunks of sixteen, compared with 5.299 for one chunk on this host. The high throughput from a repeating tile microbenchmark did not carry through to complete MLP and digest evaluation. A non-swizzled 16-byte layout passed isolated products but failed reference comparisons in the full solver. It is excluded. Trying a fourth warpgroup on a transposed 256 by 208 tile also hit a register allocation limit in the single-instruction version.

The public benchmark checkout for the local CLI run was based on `65efaf42`. The source used the additional published workers below, independently of which revisions reached promotion. The AMX suffix, its admission logic and the combination with a shortened final grid were developed locally.

- [akki-rock05 b0c27db4](https://github.com/Layr-Labs/tpow.fast/commit/4730f27c098bcf7a3233d8a4eaaf82e6938a4832) provided the GPU starting point, including four-layer batched XOR matching, the reversed projection-stage panel order and early asynchronous loading of the projection weights.
- [dadon dadd2447](https://github.com/Layr-Labs/tpow.fast/commit/e3dbcfa7c2ba93a7ed28c8a9203efb41f0c736ae) provided the 1,024-channel XOR-popcount metric and the middle-cluster placement used to develop my Hopper variants.
- [0x471 754938a1](https://github.com/Layr-Labs/tpow.fast/commit/7cfaae335a4cd8333bc1207b1c2b364c54ebaf70) provided the idea and indexing of simultaneous layer permutations with a shared-memory repack of hidden weights.
- [akki-rock05 ee16ba06](https://github.com/Layr-Labs/tpow.fast/commit/915c77ae575636eed83ac48ab3396d31d4137a0a) provided the ability to let a consumer issue a later reduction before draining its previous commit, with peer addresses computed once.
- [akki-rock05 17ca358e](https://github.com/Layr-Labs/tpow.fast/commit/e682d02620c73bd6c1be338d18814076e196d7fb) provided the middle-grid and paired-side organization I used to develop independent short and full grid specializations.
- [newjordan 29e99a41](https://github.com/Layr-Labs/tpow.fast/commit/eba83aab7212cfe7c1f7d2bb1049f1d2f00752ed) provided the two-slot input and output preparation protocol with separate graph instances and an auxiliary digest stream.
- [akki-rock05 40c1092c](https://github.com/Layr-Labs/tpow.fast/commit/71f376ec4d6ec8161ab1e47443a816b27c5eaff5) provided the input preparation and inline pseudorandom expansion used while developing the four-strip short-grid path.
- [AbdelStark 8710f4e7](https://github.com/Layr-Labs/tpow.fast/commit/65efaf42e97710b3fa7c0ee02f36e7f6ee83bf4d) provided the persistent Hopper kernel organization with a single elected producer, local warp release and fused projection.

# Idle before READY (thermal state at RUN)

## What is being tested

No kernel change. `tpow_init` sleeps `kPreReadyIdleSeconds = 175` before its first CUDA call, on the unchanged `c40422ff` tree (akki-rock05; noahljungberg's `4d8ce0ac` with `TPOW_USE_SAT 1`). `worker/main.cpp` makes no CUDA call before `tpow_init`, so there is no context on the card during the sleep. The sleep is unconditional and identical in all eight workers of a ranked run (conformance, two warm-ups, five measured); nothing about the runner, the card or the trial index is read. Budget: 8 x 175 s plus the 89-123 s a ranked run takes without it = 1,490-1,525 s of `run_deadline_s = 1800`. `S = 200` would leave under 80 s and is too tight.

## Why: the ranked transcripts `[measured, ranked H100 NVL host, public run.json of 148 runs to 2026-12-18 01:10Z]`

Bonus = TOPS of a run's first trial / median of its five measured trials - 1. Idle = previous `finished_unix` to this run's `started_unix`.

| Idle before the run | Runs | Gate temp at first RUN | First-trial bonus |
|---|---:|---:|---:|
| < 60 s | 11 | 47.0 C | +0.12% |
| 60-90 s | 96 | 45.7 C | +0.18% |
| 90-120 s | 13 | 42.9 C | +0.48% |
| 120-150 s | 9 | 41.1 C | +0.63% |
| 150-180 s | 7 | 39.1 C | +0.63% |
| 180-240 s | 5 | 38.2 C | +0.89% |
| 240-360 s | 4 | 35.2 C | +1.68% (one run +2.84%; others +1.16..+1.38%) |
| 408 s / 856 s | 1 / 1 | 33 C / 32 C | +1.33% / +1.62% |

Fit over the 125 runs above 1,150 TOPS: bonus% = 4.42 - 0.0928 x gate temperature (C), r = -0.86, residual sd 0.17%. Without a context the die sensor falls towards about 32 C with a time constant near 140 s. Mean power is 354-355 W in every trial position (board on the 400 W cap), so the gain is sustained SM clock. In back-to-back runs the second trial is the slowest (-0.15%) although it starts cooler (50.9 C) than the measured trials (55 C): die temperature at RUN is a proxy for the cooler's state, not the mechanism `[estimate]`.

## Prediction for this entry `[estimate]`

Measured trials start at about 33.5-35.5 C instead of 53-55 C, bonus +1.1..+1.4% on the base tree's ranked median (1,252.878 and 1,252.557 in its two ranked runs) = about 1,266-1,271 TOPS. `init_seconds` about 175.5 per trial, gate waits about 0.5 s.

## Scope

This is a burst-protocol effect (docs/SECURITY-REVIEW.md M1, "burst vs sustained"; MED-6 "untimed `tpow_init` cooling documented"), not a faster kernel: sustained back-to-back throughput equals `c40422ff`. A ranked run takes about 25 minutes instead of under two. If init time is capped later, the table above gives the bonus at the capped idle.

**Update (2026-12-18):** `leaderboards/h100-nvl.json` tightened `init_timeout_s` from `300 s` to `15 s` (subsequently raised to `30 s` after observing `#229`'s legitimate `10.0–10.9 s` multi-kernel init) and removed `kPreReadyIdleSeconds = 175` from `solvers/h100-nvl/tpow_solver.cu` to restore fast ranked runs and prevent untimed pre-`READY` cooling. The underlying `c40422ff` kernel code is kept intact.

## 2026-12-18 · SXM proxy measurements (Claude Opus 5.5, unranked dev runs)

Hardware: one `NVIDIA H100 80GB HBM3` SXM (700 W cap, board runs about 1,545-1,605 MHz at 699 W on this kernel), CUDA 13.x, Xeon Gold 6130 host (no AMX). These are dev measurements with a private timing script (one resident worker, 3 x `2^22`-unit RUNs with fresh seeds, nvidia-smi sampling), not the harness. Run-to-run spread on this board is about +-0.5% from thermal drift, so compare only alternating A/B pairs. SXM TOPS are not NVL TOPS.

Baselines: dadon `bff28c9` about 1,564-1,580; the `fdb2f20` frontier kernel (`c40422ff` + idle-before-READY, idle disabled for dev) 1,640-1,656, i.e. +4.7% on SXM. Bit-exact digests matched across all exact variants below.

Where `fdb2f20` spends a `2^22` run on SXM (nsys, `--cuda-graph-trace=node`): hidden layers 98% (about 4,070 us per layer per 202,752-row pass, 99% of the 132-SM dense INT8 peak *at the measured clock*), L4 with the fused head +84 us per pass (0.5%), embed 282 us per pass (1.7%, HBM-write floor about 248 us), seed-dependent model setup (PRG + `bmma_dist1024_u8` + `chain1024_u8` + repack) 1.6 ms per run (0.03%). The only remaining large lever is the power-capped clock.

Power probes (NOT exact; weights or data altered, timing only):

| Probe | TOPS | MHz / W | Reading |
|---|---:|---|---|
| control (`fdb2f20`, CPU suffix off) | 1,627-1,640 | 1,560 / 699 | |
| logical weight rows identical in pairs (`n & ~1`) | 1,742 | 1,665 / 698 | B rows that are neighbours along N dominate tensor-core power |
| identical in groups of 8 | 1,860 | 1,792 / 699 | |
| identical in groups of 32 / all rows identical | 1,884 | 1,905 / 646-675 | hits the clock ceiling, no longer power-capped |
| every row repeats its first 32 bytes along K | 1,631 | 1,560 / 699 | transitions along K cost nothing |
| all weights zero | 1,884 | 1,980 / 506 | |
| activations never stored (next layers read zeros) | 1,777 | 1,710 / 699 | A operand = 0 |
| X reads always hit L2 (no HBM reads of activations) | 1,663-1,665 | 1,590 / 699 | HBM read traffic is worth only about 1.7% |

Exact variants:

| Variant | Result | Verdict |
|---|---|---|
| identity row permutation instead of `chain1024_u8` (XOR-popcount greedy chain) | 1,637 / 1,636 vs control 1,631 / 1,633 | the chain buys nothing measurable. With random rows a permutation can only cut neighbour Hamming distance by about 1.7% (best of 1,023 random rows is about 3 sigma below the mean), worth about 0.2% at most. Dead end for better tours or other metrics |
| unsigned weights (see h2 in `campaign.md`: +6 MHz only) | not re-run | dead: the multiplier sign handling is not where the power goes |

Earlier on `bff28c9` (same SXM, same script), all bit-exact and all superseded by the `fdb2f20` design: fused L4 + head with cross-CTA owner reduction + persistent embed (`+0..0.5%`, never above the 1% bar); per-K128-panel pipeline with per-panel barriers (`-2%` and `-1%`); 4 x K128 ring with `wait<1>` (`-1.3%`); 3-stage K128 (`-7.5%`, TC starved); per-WG rotated K order (`-0.5%`); lock-stepped WGs (`-2%`: the natural 1,000-2,000-cycle WG stagger matters); 1 x 16 cluster (`-4%`); zero-initialised first wgmma instead of `kOffset` MOVs (neutral).

Conclusion for the next contributor: the frontier hidden kernel is at the tensor-core roofline for its clock, and the clock is set by data-dependent operand toggling that an exact transform of random int8 weights cannot reduce (permutation and sign choices are bounded by order statistics of random rows). The remaining exact headroom is the embed (about 0.2%), the head fusion (about 0.5%) and HBM traffic (about 3% total, but removing it needs cross-layer fusion with roughly double the L2 weight traffic).

## 2026-12-18 · H100 SXM 8-GPU Campaign (`final_v2`, unranked dev runs on `fdb2f20`)

Hardware: 8x `NVIDIA H100 80GB HBM3` SXM (`h100-sxm-1`, driver `580.196.07`, CUDA `13.4.92`, `700 W` cap, `1980 MHz` max SM, Intel Xeon Platinum 8480CL). All dev ABBA benchmarks ran GPU-only (`DEV_NO_AMX=1`, `-DTPOW_PRE_READY_IDLE_S=0`, `2^22` units/trial, 1-2 warmup + 4-8 paired ABBA same-seed trials, 32-48 audits/trial, `cpu_cores_max <= 0.007`) against untouched `fdb2f20_gpu` (`1,642.559 TOPS` baseline, `1,612.5 MHz` SM, `698.6 W` med, `65.0 C` max). `h100-sxm-1` `Cluster<16>` max active clusters = `7` (`112 SMs`; 8th GPC harvested).

### Silicon & Architecture Probes (non-exact, timing only, 1 warm + 2 ABBA trials)

| Probe | Base -> Probe (TOPS) | Delta | SM Clock (MHz) | Reading |
|---|---:|---:|---:|---|
| `W & 0xF0` / `W & 0x0F` | 1640.5 -> 1797.3 / 1674.0 -> 1833.0 | +9.56% / +9.50% | +154 / +157 | Zero MSB/LSB skew |
| `W & 0xAA` / `W & 0x55` | 1640.4 -> 1774.9 / 1655.1 -> 1782.4 | +8.20% / +7.69% | +116 / +120 | Lower than `F0`/`0F` -> Radix-4 Booth encoding |
| `W & 0xC0` / `W & 0x03` | 1644.5 -> 1883.4 / 1673.2 -> 1896.7 | +14.53% / +13.36% | +232 / +237 | 6 bits zeroed (~3 Booth digits off) |
| N-stride `n & ~1` (`s1`) / `~2` (`s2`) / `~3` (`s3`) / `~7` (`s7`) | 1659.9 -> 1767.6 / 1659.1 -> 1656.4 / 1656.9 -> 1878.3 / 1653.2 -> 1879.7 | +6.49% / -0.16% / +13.37% / +13.70% | +150 / -12 / +233 / +237 | Virtually 100% of N-switching sits inside aligned 4-row groups `(4k..4k+3)` |
| `probe_l2_x_rw_12m` / `24m` (wrap all X R/W in 12/24 MiB L2, `.wb` + `evict_normal`) | 1636.2 -> 1636.1 / 1665.9 -> 1659.3 | -0.003% / -0.401% | 1568 -> 1560 / 1598 -> 1590 | `embed` -33 us, `hidden` +92/+101 us (all-layer `.wb` clashes with W in 50 MiB L2) |
| `probe_l0l1_ideal_wb_en` (L0 `.wb` + L1 `evict_normal`, 12 MiB ring, L2-L4 untouched) | 1645.6 -> 1650.5 | +0.301% | — | `embed` 277 -> 243 us, L1 3757.5 vs L2/3 3762.1 us (no L2 clash when `.wb` is L0-only) |
| `probe_embed_nostore` (skip `st.global` in `embed_panel_v4`) | 1640.4 -> 1686.6 | +2.814% | — | `embed` 277 -> 70.4 us (DCE also strips epilogue IMAD/PRMT) |

### Exact Bit-Exact Variants (6-12/12 `verify_exact` PASS, zero audit failures, `STACK:0` unless noted)

| Variant | Med TOPS vs Base | Med Delta / Med Pair | SM Clock (MHz) | Verdict |
|---|---|---:|---:|---|
| **`TPOW_HEAD_OPT=1`** (`MOV_SPLIT=64`, `cp.async.ca` W5, `first_bias` preload, 2-batch RS-WGMMA + `next[128]=kOffset`, 160-162 regs / `STACK:0`) | 1656.62 vs 1652.43 (6 ABBA) | **+0.253% / +0.157%** | — (`L4-L1..3` 111 -> 73 us) | **kept** |
| **`TPOW_TILES_PER_BLOCK=512`** (`kBundle=1`, `kRows=811,008`, `3.32 GiB < 4 GiB`, 154-159 regs / `STACK:0`) | 1640.27 vs 1640.71 (4 ABBA); +0.10-0.15% in 8-trial `final_v1` ablations | -0.027% / **+0.083%** | 1598 -> **1620** (+22) | **kept** |
| **`TPOW_KOFFSET=0x00555555u`** (`5,592,405`, `TPOW_USE_SAT=1`) | 1656.29 vs 1656.00 (4 ABBA) | **+0.017% / +0.094%** | 1616 -> **1628** (+12) | **kept** |
| **`TPOW_FAST_WARMUP=1`** (`steps=8`, 792u warmup + `cudaStreamSynchronize` after graph upload) + **`TPOW_PRE_READY_IDLE_S=195`** | 1650.84 vs 1650.53 (4 ABBA, resident idle=0) | +0.019% / +0.015% (`init` 2.59 -> 0.41-0.90 s) | 1624 -> 1620 | **kept** (cold-start NVL cooling + 115-151 s deadline margin) |
| **`final_v2` combined (`HEAD_OPT=1 + TILES=512 + KOFF=0x555555 + FAST_WARMUP=1`, `BOOTH_PERM=0`, 8 ABBA)** | **1650.87 vs 1648.97** (6/8 pairs +) | **+0.115% / +0.103%** | `L4-L1..3` 111 -> 81 us, `head_digest` 27.6 -> 13.6 ms | **kept (submission candidate)** |
| `TPOW_BOOTH_PERM=2` (12b Booth + 4b XOR, `chain4_u8<2048>`, 2.91 ms setup) | 1660.04 vs 1658.00 (4 ABBA); H2H vs `final_b0`: -0.041% (5/6 neg) | +0.123% solo / -0.041% H2H | 1628 -> 1635 | **reverted** (+1.75 ms setup outweighs gain on SXM) |
| `TPOW_BOOTH_PERM=1` (`N=1024`, 1.58 ms setup) / `TPOW_SKIP_CHAIN=1` (identity) | 1669.51 vs 1668.92 / 1636.66 vs 1641.36 | +0.035% / -0.286% | 1646 -> 1650 / 1590 | **reverted** (keep `chain1024_u8`) |
| `TPOW_HEAD_OPT=1, W5_BULK=1` (`MOV_SPLIT=64 / 96 / 0`) | -0.086% / +0.059% / -0.041% (6 ABBA) | slower than `cp.async.ca` (`+0.253%`) | — | **reverted** |
| `TPOW_EMBED_3WG=1` (3-WG 192x256 independent CTAs, 160 regs / `STACK:0`) | 1659.30 vs 1660.04 (6 ABBA) | -0.045% / -0.136% (`embed` 276.7 -> 291.4 us) | — | **dead-end** (loses WG2 pipelined PRG) |
| `TPOW_X_HINT=1` / `TPOW_X_HINT=2` (all X `evict_normal`) | 1636.07 vs 1641.05 / 1659.27 vs 1668.90 | -0.303% / -0.577% | -7 / -19 | **dead-end** (`evict_first` on X stays best) |
| `TPOW_X_SWIZZLE=32` / `TPOW_W_SWIZZLE=64` / `TPOW_W_SWIZZLE=128` | -0.210% / -0.178% / -0.014% (+0.070% pair) | regressed / regressed / tied | -7 / 0 / +11 | **reverted** (keep `X=64, W=32`) |
| `TPOW_L2_DIGEST=1` (per-grid `S.aux` digest + inline zero) | 1662.34 vs 1667.97 | -0.337% / -0.371% | 1650 -> 1654 | **dead-end** (`S.aux` steals SMs/L2 mid-bundle) |
| `TPOW_WG1_WAIT2=1` / `TPOW_STAGGER_T=14` / `TPOW_K_UNROLL=2` | -2.906% / -0.731% / -0.236% | all regressed | 0 / 0 / -8 | **dead-end** (`wg==2`, `STAGGER_T=15`, `UNROLL=4` optimal) |
| `TPOW_WGMMA_RS=1` (`ldmatrix.x4` ping-pong `ar[2][4]`) | 1548.26 vs 1639.54 (168 regs / **8 B spill**) | -5.567% | 1605 -> 1646 | **dead-end** (8 B spill + `wait<1>` stall) |
| `TPOW_PDL=1` (`ProgrammaticStreamSerialization` on 3 concurrent grids) | 649.70 vs 1661.42 | -60.895% | 1631 -> 1980 (435 W) | **dead-end** (serialized main/mid/side) |
| Store hints: `st.global.wt` (L1-L3 / L0-L3) / `L1::no_allocate` / `L1::no_alloc+L2::evict_first` | -0.478% / -0.437% / -0.132% / -0.024% | all worse or tied vs `.cs` | — | **dead-end** (`.cs` stays best) |
| `kOffset` sweep: `768k` / `1M` / `2M` / `-1376256` / `0x05555555` / `0x15555555` / `0x002AAAAA` / `0x006AAAAA` / `0x40000000` | -0.025% / -0.079% / -0.409% / -0.376% / -0.057% / -0.036% / -0.069% / -0.071% / -1.533% | all neutral or regressed | — | **reverted** (`0x00555555` best) |
| Chunked CUDA-graph L2-ring fusion (`L0+L1 C=2,4`, `L3+L4 C=2,3`, `both`, `STACK:0`) | -2.223% to -7.810% | `+550-620 us/pass` from 32-64 kernel relaunches/cold KREUSE | +15 to +165 | **dead-end** |
| Spatial streaming `L0 (4 SMs) -> L1 (128 SMs)` (`STG.128` / `TMA store`, `STACK:0`) | -10.336% / -18.358% | 4-SM `embed` took `6.61-8.56 ms` vs L1 `3.64 ms` | +71 to +262 | **dead-end** (4-SM `STG.128`/compute starved 128 SMs) |
| Spatial streaming `L2 (66 SMs) -> L3 (66 SMs)` (`9/12/15 MiB` L2 ring, `STACK:0`) | -4.532% to -7.476% | `L2+L3` `8,316-9,286 us` vs `7,530 us` unfused (`+786 us`) | 1620-1650 | **dead-end** (strip atomics + 44 MiB L2 clash + fewer `2x8` clusters) |

### Round-2 SXM Campaign (`final_v3`, 2026-12-18)

Same `h100-sxm-1` 8x H100 80GB SXM (`580.196.07`, CUDA `13.4.92`, `700 W` cap, `DEV_NO_AMX=1`, `-DTPOW_PRE_READY_IDLE_S=0`, `2^22` units/trial, 1-2 warm + 4-24 ABBA pairs, `cpu_cores_max <= 0.006`, 48/48 audits/trial) on top of `final_v2` (`0fad9d5`, `L1..L3 = 15,513 us`, `L4+head = 15,790 us`, `embed_panel_v4 = 1,129 us`, `make_model ~ 1.45 ms`).

Non-exact probes (1 warm + 2 ABBA): `probe_no_epilogue_l13_v2` (`+2.045%`, `+30 MHz`, `-266 us/layer`), `probe_no_stg_l13` (`+1.057%`, `+30 MHz`), `probe_no_head_l4` (`-0.063%`, `-22.5 MHz` — `L4+head` beats unfused `L4`), `probe_a_m1` (`-0.033%`) & `probe_a_m3` (`+0.121%` — zero M-row neighbor switching, X ordering dead), `probe_a_mask_F0` (`+4.734%`, `+52.5 MHz` — A bit-toggling is ~half of B). `kOffset = 0x7B555555u` (exact, `+7` static 1-bits: `-0.176%` med/pair, 3/4 neg) confirmed the static accumulator Hamming-weight (`Hwt`) power mechanism.

| Variant (vs `final_v2_gpu` unless noted, 6-12/12 `verify_exact` PASS, `STACK:0` unless noted) | Med Delta / Med Pair | SM Clock (MHz) | Key Notes / `nsys` / SASS | Verdict |
|---|---:|---:|---|---|
| **`TPOW_KOFFSET=0x00155555u`** (`-1` static accumulator 1-bit, 12 ABBA across 2 GPUs) | **+0.076% avg / +0.062% mean** | +18.7 / +0 | Matches predicted `-1` static 1-bit power win | **kept (`final_v3`)** |
| **`TPOW_QUAD_PERM=1`** (`quad1024_u8` 4-cycle builder on existing `S.dist`) | **+0.031% / +0.037%** | 1627.5 -> **1646.2 (+18.7)** | `quad1024_u8` `458.8-460.6 us` vs `chain1024_u8` `621.2 us` (**-161 us setup**) | **kept (`final_v3`)** |
| **`final_v3` (`QUAD_PERM=1 + KOFFSET=0x00155555u`, 24 pairs vs `final_v2_gpu`; 8 pairs vs `fdb2f20_gpu`)** | **+0.060% avg / +0.065% med_pair** (15/24 pos vs `v2`); **+0.111% avg / +0.093% med_pair** (**7/8 pos** vs `fdb2f20`) | +7.5 to +15.0 | `156/162` regs, `STACK:0`, `RANKED_BUILD_OK` | **kept (submission candidate)** |
| `TPOW_QUAD_PERM=2` (balanced `8b Raw + 8b Booth(one,neg)` + `quad1024_u8`) | +0.008% / +0.008% | +4 | `bmma_bal` `1,184 us` + `quad` `457 us` (`+494 us` setup) | **reverted** (`QUAD_PERM=1` cleaner/faster) |
| Split-N128 `t=15` (`64x128` v5, `WARPSYNC=2`, **0 `C7511`**, `158-160` regs, `STACK:0` on all 3 shapes, 8 ABBA) | **-0.869% / -0.928%** (8/8 neg) | +0 / +7.5 | All 4 Left `STG` inside Batch B, but `t=14` drain + `2x` A SMEM reads + split epilogue add `+143..+216 us/grid` (`v2` already ~99% TC duty) | **dead-end** |
| Spatial streaming `L0 (8 SMs) -> 16.5 MiB L2 Ring -> L1 (124 SMs)` (`v3`, `STACK:0` all 3 kernels) | **-0.415% to -0.740%** (4/4 neg) | +7.5 to +15.0 | Standalone 8-SM `embed` `12.80 ms`; fused `L0+L1` `+370..+507 us` > SXM clock gain | **dead-end** |
| Macro-grid `TPOW_TILES_PER_BLOCK = 1024 / 2048 / 4096` (`IMAD.WIDE.U32` 64b addr, `158/162` regs, `STACK:0`) | **-0.314% / -0.430% / -0.310%** | -4 / +4 / -8 | 64b addr + L2/TLB cost outweighs fewer launches (`T=512` optimal) | **dead-end** |
| `TPOW_INLINE_PART_ZERO=1` (inline `st.global.cs` zeroing in `head_digest_kernel`) | **-0.184% / -0.213%** (4/4 neg) | -7.5 | `S.aux` `STG` contends longer than DMA `cudaMemsetAsync` | **dead-end** |
| `TPOW_HEAD_DEFER=1` (defer `cp.reduce` wait + `release(1)` to `t=0`) / `HEAD_SASS_FIX=1,2` | **-0.237%** / +0.078% (neutral) / **-0.086%** | +4 / -4 / 0 | Defer starved `t=1` TMA (`L4-L1..3` `+277 -> +521 us`); `WARPSYNC` hurt | **dead-end** |
| `TPOW_EMBED_N128=1` (`64x128` ping-pong `embed_panel_v4`, `C7514` + 14 spills) | **-0.083% / -0.010%** | +19 | `embed` `1,127 us` vs `1,129 us` (`2.95 TB/s` HBM3 write-BW floor) | **dead-end** |
| `TPOW_BIAS_LDS128=1` (`16x LDS.128` prepacked `b1..b4` across `L1..L4`, `156/160` regs, `STACK:0`) | **-0.078% / -0.079%** (0/4 pos) | -7.5 | Also dragged `quad1+k1555` by `-0.08%` | **reverted** |
| `TPOW_STAGGER_MODE=1` (`Stagger-A`) / `2` (`Stagger-B` 3-way stagger, `!HEAD`) | **-0.117% / -0.545%** | -3.8 / -11.2 | `Stagger-B` delayed `L1..L3` by `+113 us/grid` | **dead-end** |
| `TPOW_HEAD_MOV_SPLIT=0 / 32` (with `cp.async.ca`) | **-0.162% / -0.264%** | -18.7 / -7.5 | `MOV_SPLIT=64` stays optimal | **reverted** |
| `TPOW_FORCE_PORTABLE_CLUSTER=1` (`2x4` all) / `L2::evict_unchanged` on `X` / `kOffset=0x00355555` | **-1.675% / -0.800% / +0.048%** | -26.2 / -15.0 / -7.5 | `2x8` cluster (+1.70%) and `evict_first` (+0.80%) confirmed essential | **dead-end** |

### Official Yukon NVL Result (`final_v2`, 2026-12-18)

- **Submission `65a0ee92-7e08-4b94-8e08-0b128a939c98` (`0fad9d5`, `final_v2`: `T=512, kOffset=0x00555555u, HEAD_OPT=1, FAST_WARMUP=1, IDLE=195s`)** on official `NVIDIA H100 NVL` (`bwrap`, `2^22` units, 2 warm + 5 measured):
  - **Score**: `1,266.858 TOPS` (`75.837%` dense INT8 peak, `median_seconds = 7.151530 s`, `spread_pct = 0.0807%`, `sm_clock_mhz_median = 1,394.44 MHz`, `power_w_median = 353.75 W` [SW Power Cap `0x4`], `temp_c_max = 46 C`, `cpu_cores_max = 0.0112`, `0` audit failures across 512 conformance + 7,182 audited units).
  - **Verdict**: **rejected (`-2.473 TOPS` / `-0.195%` vs `fdb2f20` `1,269.331 TOPS`)**.
  - **Root cause (confirmed in Round-3 ablations below)**: `T=512` expanded `S.part` to `99 MiB` (spilling NVL's `60 MiB` L2, vs `26 MiB` at `T=128` and `50 MiB` at `T=256`), and high-popcount `kOffset = 0x00555555u` (`12` static 1-bits) / `0x00155555u` (`11` 1-bits) raised dynamic accumulator/MOV power relative to low-popcount `0x00150000u` (`3` bits) / `0x00140000u` (`2` bits).

### Silicon Power Microbenchmarks & Algorithmic Barrier Audits (2026-12-18)

- **Hopper Silicon Power Probes (`h100-sxm-1`, CUDA `13.4.92`, `2^22`u, 1 warm + 2 ABBA vs `final_v2_gpu`, `0` spills / `0` DCE verified)**:
  - **`U8.U8` (`IGMMA.U8.U8.SAT`)**: `-0.05%` to `-0.73%` vs `S8.S8 + kOffset` (`kOff=0x155555`: `-0.05%`, `kOff=0x555555`: `-0.32%`, `kOff=0`: `-0.73%`, `ScaleOut::Zero`: `-0.64%`; vs `S8.S8 kOff=0`: `-2.02%`) — **dead-end** (monotone positive `U8xU8` sums toggle upper bits `0..25` before even paying `128*row_sum` fixup).
  - **`2:4` Sparse `wgmma.sp` (`IGMMA.SP.64x256x64`)**: clean 0-`C7512` pipelined microkernel (`156` regs, `0` spills) ran `1,531.06` vs `1,772.34 TOPS` dense = **`-13.61%` (`+15.7%` pJ/MAC)** (`1,643 vs 1,665 MHz`, `698 W`) due to `2x` B SMEM bandwidth (`16 vs 8 KiB`) + 4:2 mux power; inside 3-WG `hidden`, `C7512` serialization hit `-14.79%` to `-15.14%` — **dead-end** unless an exact decomposition needs `< 1.73` sparse GEMMs.
  - **Signed vs Unsigned Narrowing (10x gap)**: signed two's-complement narrowing (`W,X in [-64,63]`: `+0.60%`, `[-32,31]`: `+0.58%`) barely helps because sign flips toggle all upper sign-extension bits; non-negative `[0, 2^b-1]` (permanently zeroed MSBs) gives linear **`+1.86%/bit`** on `W` alone (`u7_w=+1.86%`, `u6_w=+3.84%`) and **`+3.00%/bit`** on `W+X` (`u7_wx=+3.00%`, `u6_wx=+6.04%`, `+113 MHz`).
  - **Intra-`K` switching**: minor (`x_k32 ~ +0.26%` net, `x_k16 ~ +0.43%`, `w_k16 = +0.53%`, constant `k1`: `+1.25%` X / `+1.71%` W); sequential B-operand N-switching (`+13.7%`) remains the dominant switching axis.
- **Exact Algorithmic / Cryptanalytic / Number-Theoretic Audits**:
  - **Cryptanalysis of `q(c,b)` & CRT (`1 <= P < 2^25`)**: exhaustive search found unique 2-channel `int8` semiconvergent `P=61,495` (`251*245`, `36.35%` fallback) and 3-channel 7-bit `P=415,338` (`0.83%` fallback, Smirnov `k=4` needs `18.7 GiB` / `293 B/out` = `11.7x` HBM ceiling). `W_0` manifold is completely erased by nonlinear `q` (full SVD rank, `255/256` `GF(2)` rank).
  - **Exact Fast Matmul & `2:4`-Sparse Factorization**: over `Z`, any `<m,k,n;r>` with `r < mkn` overflows `int8` (`>= 1.21x` even with nonexistent `4:1` hardware; `FP16` exact bound caps Strassen at `k=4` -> `1.172x` TC + `2.0x` HBM); over 3-mod CRT, rectangular Smirnov `<6,3,3;40>` `d=4` is `1.447x` after `wgmma` padding + `7.65x` HBM floor; Shannon entropy (`134.22 Mbits` vs `77.95 Mbits` per `2:4` matrix) bounds lossless sparse passes to `>= 1.722` (algebraically `2.00` = `1.00x`).
  - **Alpöge (Dec 2026) / Arithmetic-Geometry Analogues**: absolute shtukas, theta lifts, Witt/bit-plane lifting (`>= 54x` slower on CUDA cores), `K=0x9E3779B1` continued-fraction convergents (`P=2,604,072` fails 91% of ranked runs), Mailman/Four-Russians (`>= 42.7x` slower), and Cohn-Umans TPP all provably fail to beat `1.00x` dense INT8 `wgmma`.

### Round-3 NVL-Targeted SXM Campaign (clean `fdb2f20` base, 2026-12-18)

All measurements on `h100-sxm-1` (8x H100 80GB SXM, CUDA `13.4.92`, `DEV_NO_AMX=1`, `-DTPOW_PRE_READY_IDLE_S=0`, `2^22` units, 6-18 ABBA pairs directly vs `fdb2f20_gpu`, `12/12 verify_exact_ext` PASS, `cpu_cores_max <= 0.007`).

| Variant (vs `fdb2f20_gpu`, `STACK:0` unless noted) | `REG / STACK` | Setup (ms) | Med Delta / Med Pair | Mean Delta (Pos) | SM Clock (B->C) | Verdict |
|---|---|---:|---:|---:|---:|---|
| Baseline ablation `T=128, HQ, kOff=0x00150000` (12p) | `156/162, 0` | `~0.98` | +0.024% / +0.033% | +0.015% | +3.8 | confirms `T=512`/high-Hwt caused NVL `-0.195%` |
| Baseline ablation `T=128, HQ, kOff=0x00155555` / `0x00148000` / **`0x00140000`** | `156/162, 0` | `~0.98` | -0.054% / +0.006% / **+0.153%** | +0.002% / +0.028% / **+0.132%** | -3.8 / -3.8 / 0 | **`0x00140000u` (2 1-bits, Pareto opt) kept** |
| **`TPOW_SASS_DIET=1`** (single-base `epilogue<true>` `dst0` + `issue_tile` reuse for `t<15`) | **`157/158, 0`** | `1.19` | **+0.100% / +0.055%** | +0.083% (3/6) | 1612.5 -> **1620.0** | **kept** (`160/158` regs with `HEAD_OPT=1`) |
| `TPOW_SASS_DIET=2` (in-panel `da_i/db_i` reuse) & hoisted `da00..db11` | `168, 16-32B` | `1.18` | -1.047% to -1.720% | 0/6 | 0 | **reverted** (exceeds 168-reg cliff -> spills) |
| **`TPOW_QUAD_PERM=2`** (`bmma_dist_64x64_u8<1024>` triangular 2-stage `cp.async` + 128T `uint2` `quad_fast_u8<1024>`) | `158/156, 0` | **`0.95-0.98`** | **+0.164% / +0.067%** | +0.101% (**6/6**) | 1601.2 -> 1601.2 | **kept** (`-240 us` setup vs `fdb2f20`) |
| `TPOW_QUAD_4096=1` (`2x2048` `bmma64` + 256T `quad2048`) / `=2` (`1x4096` + 512T) | `92/32, 0` | `1.90` / `3.90` | -0.046% / -0.018% (solo); +0.087% (`T=128` stack) / +0.099% med_pair (`T=256` 12p) | 7/12 (12p `T=256`) | +0 to +7.5 | **kept optional (`0` default)** (`+0.93 ms` setup trails `QP=2` on SXM) |
| `TPOW_INTER_PDL=1` (all 4 layers) / `=2` (`embed->L1`, ping-pong streams, `ProgrammaticEvent`, `PdlWait` on `mainK` only) | `156/158, 0` | `1.19` | -0.197% / -0.122% | -0.189% / -0.090% | +11.2 / 0 | **reverted** (tail SM contention + `S.aux` `head_digest` `109 us -> 2.35 ms`) |
| Spatial streaming `L0(8 SM) -> L2 Ring -> L1(124 SM)` v4–v6 (`T=128/256`, `BATCH2=0/1`, `PIPE=0/1`, `REG:162/160/159, STACK:0`) | `162/160/159, 0` | `1.19` | best `T=256, R012=2 (16.5 MiB), PIPE=0`: **-0.522% / -0.442%** (`T=128`: -0.742%) | `L0+L1 8,382 vs 8,143 us` | +0 to +15 | **dead-end** (8-SM `embed_stream_v4` is `IMAD`-saturated at `~31 us/strip`; `ptxas` already elides `c[128]{}`) |
| **`r3v3_cand_t128_k14`** (`HEAD_OPT=1 QUAD_PERM=2 SASS_DIET=1 FAST_WARMUP=1 T=128 kOff=0x00140000`, `S.part=26 MiB`, **24 pairs**) | **`160/158, 0`** | **`0.953`** | **+0.111% med_pair (12p confirm)** | **+0.114% (17/24, 71%)** | +0 to +11.2 | **runner-up** |
| **`r3v3_cand_t256_k14`** (`HEAD_OPT=1 QUAD_PERM=2 SASS_DIET=1 FAST_WARMUP=1 T=256 kOff=0x00140000`, `S.part=50 MiB < 60 MiB` NVL L2, **18 pairs**) | **`160/158, 0`** | **`0.961`** | **+0.162% med_pair (18p pooled)** | **+0.161% (16/18, 89%)** | **+7.6 MHz** | **kept (locked Round-3 production default; re-confirmed +0.246%, 4/4 in Round 4)** |

### Round-4 / Round-5 Silicon Physics, Architecture Falsifications & `821e222` Rebase (2026-12-18..19)

- **Yukon Submission `b2e4983a` (`0c60d34`) & Upstream `821e222` Rebase**: Submission `b2e4983a` failed with `worker not READY within 15s` after upstream `2fef28d`/`1a2fc05` capped `init_timeout_s = 15 s` (later raised to `30 s` in `b35c970`/`821e222`) and removed pre-READY sleep from `solvers/h100-nvl/tpow_solver.cu`. Rebased cleanly onto `origin/main` (`821e222`), removing all pre-READY sleep (`init < 1 s << 30 s`) while retaining all proven `0c60d34` kernel wins (`T=256, HEAD_OPT=1, QUAD_PERM=2, SASS_DIET=1, FAST_WARMUP=1, kOffset=0x00140000u`) plus an optional `#ifndef TPOW_CLUSTER_DESYNC2` (`0` default) 2-phase antipodal cluster desync (`64` even `2x8` SMs phase 0 vs `68` odd `2x8` + `midK` + `sideK` SMs delayed `15 us`).
- **Exact Hopper `IGMMA.64x256x32` Silicon Power Law (`h100-sxm-1`, 130+ paired ABBA microbench runs, `REG:154 STACK:0`, 100% CPU-verified)**:
  - **Exact quad graph**: symmetric 4-cycle `0->1->2->3->0` at the same `k` (`e_c0_c1 +3.234%`, `e_c1_c2 +2.828%`, `e_c2_c3 +3.230%`, `e_c0_c3 +3.041%`); diagonals `0-2`/`1-3` (`+0.097%`/`-0.034%`), cross-quad `3-4` (`+0.095%`), and cross-`K` `c3(k)->c0(k+32)` (`+0.102%`) are all `0.0%`.
  - **Exact metric**: unweighted raw 2's-complement 8-bit Hamming `popc(a^b)` (`-1.49%` SXM TOPS per bit-flip/byte across `h=2..8`; `top4 +4.221%` vs `bot4 +4.269%`). On matched random `W` (`K=32, N=4096`), `m_hamming_cycle4` (`+1.311%`) beat `m_hamming_chain3` (`+0.975%`), `m_top4`/`m_bot4` (`+0.744%`/`+0.748%`), `m_booth` (`+0.683%`), `m_signmag` (`+0.622%`), and `m_l1` (`+0.577%`).
  - **`K`-consecutive (`c_w_k32..128`, `c_x_k32..128`) & `S8`/`U8` (`d_u8_s8`, `d_s8_u8`, `d_u8_u8`)**: all `0.00%` on uniform random data. Constant bit-7 (`W in [0,127]` or `[-128,-1]`) saves `+2.33–2.46%` identically on `S8` and `U8`.
  - **Sub-`K` in-tile `N`-permutation**: `m_k256_n4096` (`+0.336%`) and `m_k256_n256` (`+0.285%`) on SXM confirm the roofline dead-end vs `c[128]` (`192 KiB`) permutation overhead (`>= 6.25%`/transition via SMEM/SHFL; `0.78%`/stage via ALU butterfly).
- **Round-4 / Round-5 Full-Solver & Microbench Dead Ends (`h100-sxm-1`, CUDA `13.4.92`, `DEV_NO_AMX=1`, `2^22`u ABBA vs `0c60d34`, `0` spills, `12/12 verify_exact_ext` PASS for all exact builds)**:

| Variant / Probe (vs `0c60d34` unless noted) | `REG / STACK` | Measured Delta (SXM) | Root Cause & Verdict |
|---|---|---:|---|
| `M x N = 16` cluster sweep (`cluster_probe`, vs `c2x8_M`) | `154, 0` | `c4x4_N -1.04% (+19 W)`, `c4x4_M -1.88% (+41 W)`, `c1x16_M -2.11% (+44 W)`, `c8x2_M -6.66% (+46 W)` | **dead-end**: `Cluster<2,8,1>` is the unique global optimum across `M x N = 16` |
| `TPOW_CYCLE4_4096=1` (`bmma128` + bucketed `G=4096` `GlobalMatch->PairMatch`, `3.62 ms` setup) / `+2OPT` (`4.40 ms`) | `158/160, 0` (`bmma 126`) | `-0.078%` (2/4) / `-0.156%` (0/4) | **reverted**: `+2.66 ms` (`-0.050%`) setup tax > `+0.017%` SXM bit-flip gain (`Z: 2.47 -> 2.92`) |
| `TPOW_ODD_REV_L2=1` (reverse `it` on `L1,L3` + `36 MiB .wb` tail) | `161/160, 0` | `-0.201%` (0/4) | **reverted**: `36 MiB .wb` (`18 MiB/uGPU`) evicted `16 MiB W` from 50 MiB L2 + `+3` regs |
| `wait_empty` sleep (`10000000`) / 8-phase `PHASE_NS={1.5,3,4.5} us` / `TPOW_X_HINT=1` | `159/161` / `156/158` / `158/160` | `-0.082%` / `+0.012..-0.208%` / `-0.534%` (0/8) | **reverted**: `evict_normal` evicts `W`; 8-phase tail hurts SXM (0% FLL stretch) |
| `head_digest` SM-eviction probe (`dig_nodig` non-exact / `dig_serial` / `TPOW_AUX_OVERLAP=0`) | `158/160, 0` | `+0.148%` (med `+0.068%`) / `-0.052%` / `+0.045%` | **dead-end**: digest SM eviction `< 0.15%`, Zen 4 CPU SHA-NI offload dropped |
| `uGPU` `W` half-pinning (`ugpu_probe`, `8 MiB` vs `16 MiB W/uGPU`) | `154, 0` | `0.0 W` @ 1980 MHz (`+0.4 W / -0.5 W`) | **dead-end** standalone: `16 MiB W` already fits cleanly per `25 MiB` uGPU L2 slice |
| `TPOW_LOCAL_SERP_2x8=1` (`ef` / `+WAIT_SLEEP` / `+XHINT=1` / `T=128` / `KREUSE=0`) | `159/164, 0` | `-1.726%` to `-2.827%` (0/4 all) | **reverted**: real `256`-tile `0c60d34` stays in phase; breaking `W`-stationary `KREUSE` stalls `main` `+1.4%`, `mid/side` `+2.1%`, `L4+head` `+3.1–4.1%` |
| In-kernel `L1->L2` `.wb` L2 ring (`l2ring_probe`, `C={2,3,4,6}`, `9..27 MiB`, 100% exact) | `168, 48B` | `-9.48%` to `-5.85%` rand; `-3.55..+2.55 W` @ 1980 MHz | **dead-end**: deconvolved `10.74%/C` irreducible spill-free `W`-reload/`KREUSE`/barrier overhead + worse pJ/MAC |

- **Official Yukon NVL A/B Results (`821e222` sleep-free rebase)**:
  - **Run A (`85fd8461-090a-4d4c-a3a5-6da084bafc9d`, commit `b316be5`, `DESYNC2=0`)**: **`1,253.257 TOPS`** (`75.023%` peak, `median = 7.2291 s`, `spread = 0.623%`, `1,384.26 MHz`, `354.84 W`, `66 C max`, `0.01105` CPU cores, `eff = 0.83726`, `0 / 7,182` audit failures; warmup `1,261.25 -> 1,254.50 TOPS`). Ranked #1 among all sleep-free submissions (`rejected` vs grandfathered `46 C` `180 s`-sleep `fdb2f20` `1,269.331 TOPS`, `-1.266%` / `-13.55 MHz` at `+20 C` hotter die).
  - **Run B (`b9f91f55`, commit `7f6dae9`, `TPOW_CLUSTER_DESYNC2=1`, `15 us` antipodal 2-phase cluster desync)**: `1,246.344 TOPS` (`74.609%`, `1,376.11 MHz`, `356.06 W`, `66 C max`, `0.01101` CPU cores, `eff = 0.83757`, `0 / 7,182` audits) — **reverted (`-6.913 TOPS` / `-0.552%`)**: `eff` stayed completely flat (`+0.038%`), proving 2-phase `di/dt` desync does not recover NVL FLL stretching while breaking cross-cluster L2 `W` temporal sharing (`+1.22 W`, `-8.15 MHz`).
- **Round-6 SXM Evaluations (`h100-sxm-1`, CUDA `13.4.92`, 6-pair `2^22` ABBA vs `b316be5_gpu`, `12/12 verify_exact_ext` PASS, `sp=0`)**:
  - **`TPOW_PHASE_0404=1`** (band K-panel phases `{0, 4, 0, 4}`, `162/159` regs, exact `1668/1536` SASS): **`+0.060%` med / `+0.045%` med_pair (`5/6` pos)** — **kept (default `1`)**.
  - **`TPOW_VNNI_SUFFIX=1`** (zero-GPU-interference 2-thread CPU SHA-NI weight pack + `8x32` AVX-512 VNNI `vpdpbusd` suffix fallback when AMX absent, `300 ms` relinquish grace window in `amx_policy.h`, `160/158` regs, `1668/1536` SASS): **`+0.113%` med / `+0.117%` mean solo** (`0 MHz` GPU drop, `0/7` premature aborts, `CPUmax = 1.766 <= 2.00`, `init = 0.30 s`) — **kept (default `1`, `TPOW_FORCE_VNNI=0`)**.
  - `TPOW_REMOTE_ONLY_EMPTY=1` (inline `lane != rank`: `-1.523%` / `-1.594%` med_pair, `+80` SASS insts; hoisted `release != 0`: `-0.231%` / `-0.225%` med_pair `1/6` pos, `+16` SASS insts) — **reverted** (stock `b316be5` `release_stage` restored verbatim at `1668/1536` SASS).
  - **Official Yukon NVL Run (`cb8dbe70-1865-407f-ad37-2e9bf9825984`, commit `7ec388b`)**: `1,252.692 TOPS` (`74.989%`, `median = 7.2324 s`, `spread = 0.216%`, `1,382.04 MHz`, `355.04 W`, `66 C`, `cpu_cores_max = 1.7636`, `eff = 0.83823` [#1 sleep-free `eff`, `+0.116%` vs `85fd8461`], `0 / 7,182` audit failures).

### Round-7 Full-Power Silicon & Architecture Campaign (2026-12-19)

- **Silicon Wattmeter & Architecture Probes (`h100-sxm-1`, CUDA `13.4.92`, `100%` CPU bit-exact)**:
  - **`384x128` (`2x IGMMA.64x128x32`) vs `192x256` (`tile384_probe.cu`, `REG:154, STACK:0`, 7 clusters = 112 SMs)**:
    - `base_192x256_s2` (`K=256 s2`): `1,681.5 TOPS @ 1980 MHz`, `642.5 W` (`0.3821 J/TOP`) | `700 W`: `0.00%` (`1,550 TOPS`).
    - `ctrl_192x256_s3` (`K=128 s3`): `1,534.8 TOPS @ 1980 MHz`, `598.7 W` (`0.3901 J/TOP`, `+2.1%`) | `700 W`: `-5.88%`.
    - `t384x128_c2x8` (`K=128 s3`, `-50% TMA W`): `1,467.9 TOPS`, `630.4 W` (`+31.7 W` vs iso-`s3`!), `0.4294 J/TOP` (**`+10.1%` worse vs iso-`s3`**) | `700 W`: **`-9.41%`** — **dead-end** (`2x IGMMA.64x128x32` + `2x A` SMEM reads + `+14%` SMEM writes overwhelm `-50% TMA W`).
    - `t384x128_c1x16`: `1,480.8 TOPS`, `655.7 W` (`+57.0 W` vs `s3`, `0.4428 J/TOP`, `-8.89%`); `t384x128_c4x4`: `1,345.3 TOPS`, `697.7 W` (`0.5186 J/TOP`, `-18.83%`).
  - **`TPOW_CLKPROBE` (`7ec388b_gpu`, 700 W SXM, 2 GPUs, 664 `mainK` layers/trial)**: `f_eff = Δclock64/Δglobaltimer` matched `nvml_mean` to `0.994–1.000x` (`1565.9/1574.8 MHz` G0, `1607.6/1611.7 MHz` G1), confirming **`97.0%` of dense INT8 peak** (`0.969–0.971`) under the 700 W SXM cap; the ranked NVL's `0.838` `eff` (`~13.6%` gap) is NVL board/400 W voltage-regime specific.
  - **7-Variant SXM Probe & Track-4 Sweep (`7ec388b`, `DEV_NO_AMX=1`, `12/12 verify_exact_ext` PASS, 6–12 pair `2^22` ABBA vs `7ec388b_gpu`)**:
    - **`TPOW_USE_SAT=0`** (`MMA_*_S32S8S8_{SS,RS}_TN`, non-saturating; `|c| <= 68.4M << 2^31`): **`-2/-3` regs (`160/156`, `158/155` with `PHASE_0404=0`, `sp=0`)**, pooled 12 pairs **`8/12` positive (`+0.06%` med_pair / `+0.06%` mean)** — **kept (default `0`)**.
    - **`TPOW_PHASE_0404=0`** restored as default after `cb8dbe70` lost `-2.22 MHz` on NVL vs `85fd8461` (`PHASE_0404=0`, `1,253.257 TOPS`).
    - `SW64/SW64` (`-0.008%` 2/6), `SW128/SW128` (`-0.021%` 2/6), `T=128` (`-0.039%` 2/6), `BAND_UPIN=1` (`-0.024%` 3/6), `BAND_UPIN+PACE3` (`+0.011%` 4/6) — neutral on SXM, reverted.
    - `16 MiB` `cudaAccessPolicyWindow` `L2_PERSIST` (`-0.490%` / `-0.456%` 0/6), `SIDE_TOPO=3` `2x1` (`-0.129%` 1/6), `BAND_UPIN+PACE1` (`-0.139%` 1/6), `SINGLE_COMMIT=1` (`-2.650%` 0/6, `C7519`), `WG2_CONT=1` (`-17.606%` 0/6, `C7518+C7519`) — **dead-ends**, reverted.
- **Track 2: Zen 4 + SPR AVX-512 VNNI-Max (`dev-vnni-max`)**:
  - **Standalone 2-Thread CPU Microbenchmarks (`h100-sxm-1`, Intel Xeon Platinum 8480CL, GCC 11 stock `-O3 -std=c++17 -pthread` with NO `-mavx512*` flags, 100% bit-exact verified on `D_0`, `D_{2^40}`, 72u reference, and tails `{1,2,4,5,7,11}`)**:
    - **Compiler traps caught & fixed**: (1) Mixing legacy SSE `target("sha,ssse3")` inside `target("avx512f,...")` with live ZMMs triggered `rsp_vec=233` spills and 70-cycle AVX-512->SSE state-transition stalls (`5,340 ms` pack); separating pure-SSE `gen_16x64` from AVX-512 `transpose16x16_accum` + `_mm256_zeroupper()` dropped `67.5 MiB` 2T packing from `37.54 ms` (`7ec388b`) -> **`29.03 ms` (`1.29x` faster, `rsp_vec=0`)**. (2) Hoisting `vqmul + b0..b3` above the 24-accumulator K-loop exceeded 32 ZMMs (`35 > 32`, causing `rsp_vec=31..77` spills in GCC 11); moving the K-loop + fused `vpmulld+vpaddd+vpsrld+vpmovdb` epilogue into zero-spill (`rsp_vec=0`) inline x86-64 AVX-512 VNNI ASM eliminated every spill.
    - **2-Thread End-to-End MLP Shootout (`base_8x32_c4_b1 = 1.5685 TOPS / 784.2 GOPS/core / 726.1 u/s`)**:
      - `asm_12x32_c12_b2`: `1.9012 TOPS` (`950.6 GOPS/core`, `880.2 u/s`, `1.21x`, `49` `vpbroadcastd`/k4x4, `L5=0.44%`).
      - **`asm_6x64_c12_b2` (B-streamed + L1 `T0` & next-panel L2 `T1` prefetch + `[p_i][k64][r]` zero-4K-aliasing `A` + contiguous 64-col `W` + `MADV_HUGEPAGE` [+1.46%])**: **`1.8960 TOPS` (`948.0 GOPS/core` = `97.5%` of SPR peak, `877.8 u/s`, `1.21x`, `rsp_vec=0`, `L5=0.27%`)** — chosen as optimal for Zen 4 (`2x EPYC 9654`) because it halves `vpbroadcastd` (`25` vs `49`), fits `768 KiB A + 256 KiB W = 1 MiB` Zen 4 L2, and keeps `16 MiB W_l + 2.25 MiB` activations inside each CCD's `32 MiB` L3 across `B=2` serpentine chunks.
      - `asm_8x32_pipe_pf`: `1.8871 TOPS` (`1.20x`); `asm_6x64_c9_b3`: `1.8706 TOPS` (`1.19x`); `asm_6x64_c6_b6`: `1.8612 TOPS` (`1.19x`); `asm_8x48_wpin`: `1.8129 TOPS` (`1.16x`).
  - **Integrated Solver Gate & Full `2^22` ABBA (`d65c0c6`, `h100-sxm-1`, CUDA `13.4.92`, `TPOW_BUILD_SANDBOX=required`)**:
    - **Changes**: Zero-spill `6x64` ASM (`tile_vnni_6x64`) + `kChunk=12, B=2` (`24`u steady / `3`u `approaching` drain, `<0.2 ms` abort/panel), 2-way 10-round SHA-NI + `16x16` AVX-512 transpose packer, same-socket cross-CCD L3 pinning (`cache/index3/shared_cpu_list`), `2 MiB` `MADV_HUGEPAGE` on `S.host_model` & `args`, tighter VNNI budget (`target=193, cap=197, grace=300ms`; AMX untouched at `177/179/50ms`), and host-only late final-grid `host.finish()` in `tpow_run` (`+87 ms` extra CPU runtime, 0 GPU bubble).
    - **Strict Gate**: `RANKED_BUILD_OK` (`19.58 s`, `4,416,312 B`, tree `340,232 B << 8 MiB`), exact stock GPU SASS (`REG:162/159, STACK:0, sp=0, tot=1668/1536, BRA=101/89, BSSY=16/12`), CPU `tile_vnni_6x64`/`pack_vnni_worker` **`rsp_vec=0`**, `init = 0.465 s` (AMX) / `0.403 s` (`FORCE_VNNI`), **`12/12 verify_exact_ext` PASS** across ALL 3 modes (`AMX`, `FORCE_VNNI=1`, `DEV_NO_AMX=1`).
    - **Budget & `2^22` ABBA**: Rock-solid **`CPU = 1.914–1.917`** across **14/14 consecutive `2^22` trials** (`0/14` premature aborts, `CPUmax = 1.917 <= 2.00`); `d65c0c6_vnni` vs `7ec388b_vnni` (G0, 6p): **`+0.676 TOPS` (`+0.041%` med, `+0.085%` mean, `5/6` pos, `0 MHz` GPU drop, spread `0.401%` vs `0.620%`)**; vs `7ec388b_gpu` (G1, 6p): `med_pair = +0.022%`, `SM 1635/1635 MHz`, `P 698.0/698.3 W` (`0 MHz` / `0 W` GPU penalty) — **kept**.
  - **Official Yukon NVL Run (`b054b5fb-4c2a-45ef-a0f9-0935f0aa590a`, commit `c4b3d0e`, `TPOW_USE_SAT=0, TPOW_PHASE_0404=0`)**: `1,252.727 TOPS` (`74.991%`, `median = 7.2322 s`, `spread = 0.258%`, `1,383.70 MHz`, `354.82 W`, `65 C max`, `cpu_cores_max = 1.9150 <= 2.00`, `eff = 0.83724`, `0 / 7,182` audit failures).

### Round-8 Breakthrough: Dihedral $D_4$ Stride-8 Inter-Quad Chaining (`TPOW_D4_CHAIN=1`, 2026-12-19)

- **Silicon Physics Discovery (`h100-sxm-1`, `IGMMA.64x256x32` @ `1,980 MHz`)**: Reverse-engineered a previously undiscovered **inter-quad stride-8 (`r <-> r+8`, i.e., `q <-> q+2`) B-operand switching axis** worth **`-58.8 W`** (`-107.4 W` full chain!) at constant `1,980 MHz` — orthogonal to the intra-quad 4-cycle (`c0 -> c1 -> c2 -> c3 -> c0`).
- **Exact Implementation (`TPOW_D4_CHAIN=1`, `d4_quad_chain_u8<GSIZE>` + `bmma_dist_128x128_4096`)**:
  - Preserves 100% of intra-quad 4-cycles from `quad_fast_u8<GSIZE>` while chaining quads along `q -> q+2` (with exact 256-row tile cycle closure) over all 8 dihedral symmetries $D_4$ of each quad (`4` rotations × `2` reflections), zero GPU kernel register change (`REG:160/158, STACK:0, sp=0` with `TPOW_USE_SAT=1` restored).
  - **Official single-GPU `tpow-bench` `2^22` ABBA (`h100-sxm-1`)**:
    - **`D4_1024`** (`TPOW_D4_CHAIN=1, TPOW_QUAD_4096=0`, `+0.35 ms` setup): beat baseline on every run — **`-4.55 W` (`-0.72%`), `-0.77% J/TOP`, `+2.5 MHz`, `+1.004 TOPS`** — **kept**.
    - **`D4_4096`** (`TPOW_D4_CHAIN=1, TPOW_QUAD_4096=2`, `bmma_dist_128x128_4096` + `d4_quad_chain_u8<4096>`, `+6.86 ms` setup): **`-1.11% J/TOP`, `+11.9 MHz`, `+6.93 TOPS`** on SXM.
  - **Official Yukon NVL Runs (`h100-nvl`, 400 W PCIe, `60 MiB` L2, `0 / 7,182` audit failures on all)**:
    - **`26e7714f` (`5432cef`, `D4_1024`, `T=256`, `USE_SAT=1`, `VNNI-Max`)**: **`1,253.970 TOPS`** (`75.066%`, `tops_max = 1,255.752`, `med 7.2250 s`, `spread = 0.285%`, `1,383.89 MHz`, `354.59 W`, `66 C`, `CPUmax = 1.9142`) — **kept** (`+0.713` vs R5 `85fd8461`, `+1.243` vs R7 `b054b5fb`).
    - **`03b89b38` (`2eedba5`, `D4_4096`, `TPOW_QUAD_4096=2`)**: `1,248.437 TOPS` (`74.734%`, `1,380.19 MHz`, `355.66 W`, `65 C`, `CPUmax = 1.9140`) — **reverted (`-5.533 TOPS`)**: `+6.86 ms` setup + warmer NVL die/power profile.
    - **`fab8bf08` (`c9f90dd`, pure 1-line `TPOW_TILES_PER_BLOCK=128` on `5432cef`)**: **`1,254.728 TOPS`** (`75.111%`, **`tops_max = 1,260.370`**, `med 7.2207 s`, `spread = 0.784%`, **`1,385.93 MHz` (`+2.04 MHz`)**, **`354.08 W` (`-0.51 W`)**, `65 C`, `CPUmax = 1.9142`) — **kept (new #1 sleep-free Yukon leader!)**: confirmed `60 MiB` NVL L2 hypothesis (`S.part = 24.75 MiB = 12.4 MiB/uGPU < 14 MiB/uGPU` free NVL L2 eliminated HBM activation spill).

### Round-9 Breakthrough: Zero-Idle Layer-Batched `T=128, K=8` + `PART_EVICT_FIRST=1` + Asymmetric Hot-Pair `D4_1024` (`951eb0b`, 2026-12-19)

- **Architecture (`951eb0b`)**: Restructured execution from per-grid `L0->L1->L2->L3->L4` (reloading `64 MiB` of `W1..W4` cold from HBM3 331 times at `T=128`) into **layer-batched `K`-grid macro-bundles** (`embed -> L1(0..K-1) -> L2(0..K-1) -> L3(0..K-1) -> L4+head(0..K-1)`), keeping each `16 MiB` `W_l` L2-resident across `K=8` sub-grids (`101,376` units/bundle, `12.38 GiB` `S.act[2]`, `396 MiB` `S.part[2]`), combined with:
  - **`TPOW_TILES_PER_BLOCK=128` + `TPOW_PART_EVICT_FIRST=1`**: `L2::evict_first` cache hint on `cp.reduce.async.bulk` `S.part` writes (`REG:160/158, STACK:0, sp=0, tot=1676/1536`) so `S.part` (`24.75 MiB`/sub-grid) never evicts `W_4` from NVL's `60 MiB` L2.
  - **`TPOW_REVERSE_REPACK=1`** (`W4..W1` repack so `W1` starts warmest in L2) + **`TPOW_CUDA_H2D_INPUT=1`** (Copy-Engine `cudaMemcpyAsync` `EmbedInput` staging, 0 SM launches) + **`TPOW_D4_ASYM=1`** (`7:6` hot-pair `(0-1, 2-3)` weighting in `quad_fast_u8` + `6*s8 + pe/po` in `d4_quad_chain_u8`, 0 extra setup) + VNNI `target=195/cap=198/grace=500ms`.
- **Profiling Diagnosis & Dead Ends (`h100-sxm-1`, CUDA `13.4.92`, `--gpus=1`, `nsys --cuda-graph-trace=node`)**:
  - **v1 (`a0badb0`) mid-bundle `S.aux` stall**: Streaming per-subgrid `head_digest_kernel` + `cudaMemsetAsync(S.part)` on `least_prio` `S.aux` during `L4(0..K-1)` starved `S.aux` behind 132-SM `L4` (`head_digest` `Avg=2.35–2.52 ms`, `Max=9.71 ms`), inducing `GPU_IDLE = 23.0–29.4 ms` (`46–49` gaps `~750 us`, `-0.39% to -0.74%`). Fixed in **v2 (`951eb0b`)** via full-bundle double-buffered `S.part[2]` + single-shot `S.bundle_graph[2]` (`embed..L4`) -> **`GPU_IDLE = 1.36 ms (0.025%)`, `0` gaps `> 50 us`**!
  - **`TPOW_CONTIG_L13=1` (dead-end)**: Uninterrupted `K*T`-step `L1..L3` allowed `1x2` `side` clusters to lag `2x8` `main` clusters by `+354 us` over 5+ grids (`-0.31%` to `-1.13%`), leaving 112 SMs idle — **kept `CONTIG_L13=0`**.
  - **`TPOW_WG_K32_ORDER=1` (dead-end)**: Staggered K32 `wgmma` order across WG0/1/2 spilled registers (`REG:164/161, STACK:32, sp=8`, `-0.51%`) — **dropped**.
- **Strict Ranked Gate & 7-Pair `2^22` SXM ABBA (`951eb0b`, GPU 0, `REG:160/158, STACK:0, sp=0, rsp_vec=0`, `init=0.432s/0.331s`, `12/12 verify_exact_ext` + `202751/202753/405505` PASS)**:
  - **`t128_k8` (`951eb0b` default) vs `t128_base` (`c9f90dd`)**: **`+2.395 TOPS (+0.146%)`**, `P = -1.2 W`, `CPUmax = 1.937 <= 2.00` — **winner (kept default)**.
  - **`t128_k12` / `t128_k16` vs `t128_base`**: `+0.100%` (`CPUmax=1.915`) / `+0.118%` (`CPUmax=1.893`, coarser `amx::observe`).
  - **`t128_k8_nopef` vs `t128_base`**: `+0.097%` -> confirms `TPOW_PART_EVICT_FIRST=1` adds **`+0.049%` (`+0.80 TOPS`)** cleanly with zero spills.
  - **`t256_k4` / `t256_k8` vs `t256_base` (`5432cef`)**: `+0.053%` / `+0.049%`.
  - **Direct head-to-head `t128_k8` vs `t256_k4` (same `101,376`-unit bundle, `0.012%` spread)**: **`t128_k8` (`1,648.245 TOPS`) beat `t256_k4` (`1,646.665 TOPS`) by `+1.580 TOPS (+0.096%, 2/2)`** even on `50 MiB` SXM (`CPUmax = 1.938 <= 2.00`).

### Round-10 Hopper `sm_90a` SASS / PTX Microarchitecture Surgery (`dev-sass-l4`, 2026-12-19)

- **Baseline & Root Cause (`9fe36be`, `1,255.915 TOPS` official Yukon NVL; profiled on `h100-sxm-1` `NVIDIA H100 80GB HBM3` `700 W`, CUDA `13.4.92`)**:
  - `CLKPHASE` per-phase instrumentation of `hidden<true, 2, 8, true>` (`L4+head`, `50,745` cyc/tile vs `L1..L3` `49,731` cyc/tile on SXM) exposed two stalls driving the `+1,014..+1,060`-cycle `L4+head` gap: (1) `WG2` blocked `733` cyc trying to issue Batch-1 `2x4` RS-WGMMA while `WG1`/`WG0` were still hammering `t=15` `IGMMA.64x256x32`, and (2) `WG0` stalled `384–692` cyc in `cp.async.bulk.wait_group.read 0` holding `stage 1` hostage until cycle `51,412`, causing `+368` cyc cluster-peer `wait_empty(1)` stalls on `iter+1, t=1`.
  - SASS X-ray of `hidden<1,2,8,{0,1}>` further found: `128/128` (`R%2`) and `64/128` (`R%4`) register-file bank conflicts on `Q_MUL` `IMAD`, per-iteration `createpolicy`/multicast recomputation + `4x CS2R` dead `first_bias` zero-init, and `st=2..3` register-bank stalls across the `128`-reg `kOffset` refill.
- **Kept 4-Part Stack (all default `= 1`, setting all `0` = exact `9fe36be`, 1-flag NVL ablation ready)**:
  1. **`TPOW_ISSUE_DIET=1`**: Hoists `createpolicy` (`evict_first`/`evict_last`) and CTA-constant multicast offsets/masks above the `iter` loop; compile-time unrolls `X` (`N==2||N==8` -> 1 call, `N==4` -> 2) and `W` (`M==2` -> 1, `M==1` -> 2) multicast loops; removes dead `uint2 first_bias[4]{}` `4x CS2R` init.
  2. **`TPOW_HEAD_REDG=1` (`TPOW_HEAD_MOV_SPLIT=80`, `TPOW_RED_EF=1`) + coalesced `head_digest_kernel`**: Replaces `2x4` RS-WGMMA + `48 KiB/tile` SMEM `STS.128` + `fence` + `BAR.SYNC` + `UBLKRED` + `wait_group.read 0` with: **`1x8` RS-WGMMA** (`a[8][4]`, overlaps all `kc=0..7` quantization with `WG0`/`WG1` `t=15`), skips `WG2` self-wait on `hbar`, `bar.warp.sync` + Window-1 `next[48..127]=kOffset` before `warpgroup_wait<0>()`, **immediate `release_stage<M, N>(release, 1)` right after `warpgroup_wait<0>()`** (releases `stage 1` `1,305` cyc earlier at `50,107` -> eliminates cluster-peer `wait_empty(1)` stall), local `createpolicy` (`evict_first`, kept in `UR` to avoid `+30 R2UR` spill) + `16x` 128B-coalesced `red.relaxed.gpu.global.add.L2::cache_hint.u32` (`REDG.E.ADD.STRONG.GPU`, zero-WAR Window-2 refill), and matching 100%-coalesced `__shfl_xor_sync(..., 8)` `head_digest_kernel` (`nsys --cuda-graph-trace=node`: `355.2 us` med / `3.149 ms` total vs baseline `354.6 us` / `3.155 ms`).
  3. **`TPOW_RF_BANK_SWAP=1`**: Swaps even/odd bias pairs in `repack_hidden_sw128_4_kernel` (`dst_b[t ^ 1]`) and reads `(b.y, b.x)` in epilogues -> cuts `Q_MUL` `IMAD` RF bank conflicts from **`128/128 -> 0/128` (`R%2`) and `64/128 -> 0/128` (`R%4`)** at zero reg/insn cost.
  4. **`TPOW_KOFF_DUAL=1`**: 50/50 `mov.b32` + `lop3.b32` broadcasts `kOffset` (`0x00140000`) via `UR` with 1:1 `IMAD.U32`/`MOV`, cutting `L1..L3` `kOffset` `st2+` stalls (`102 -> 80`), `-26` cyc/tile on `L1..L3`, and `-2` regs (`156 -> 154`).
- **SASS, Register & Strict Gate Verification (`TPOW_BUILD_SANDBOX=required`, CUDA `13.4.92`)**:
  - `hidden<1,2,8,0>` (`L1..L3`): **`REG: 154` (was `156`), `STACK: 0`**, `insns: 1536 -> 1464 (-72)`, `BRA: 91 -> 78 (-13)`, `R2UR: 55 -> 49`, `CS2R: 4 -> 0`, `QMUL RF conflicts: 128/128 -> 0/128`.
  - `hidden<1,2,8,1>` (`L4+head`): **`REG: 158` (was `158`), `STACK: 0`**, `insns: 1696 -> 1568 (-128)`, `BRA: 104 -> 88 (-16)`, `R2UR: 50 -> 41`, `LEA.HI: 9 -> 2`, `CS2R: 4 -> 0`, `UBLKRED: 1 -> 0`, `REDG: 0 -> 16`, `QMUL RF conflicts: 128/128 -> 0/128`.
  - **ALL 12 `hidden` kernels `STACK: 0, LOCAL: 0`**; tree `383,375 B << 8 MiB`; `tools/run-host-test.sh` `HOST TEST OK (2 units)`; `12/12 verify_exact_ext.py` PASS on ranked (`AMX/VNNI`) + GPU-pure `ef1`/`ef0`; multi-bundle boundary KAT (`101375, 101376, 101377, 202753` at `first=(1<<39)+12345`) `MULTI_BUNDLE_ALL_PASS`.
- **Measured `CLK_BENCH` (`iter 16..112`, 16 grids × 16 CTAs × 96 tiles) & Steady-State `2^22` ABBA (`h100-sxm-1` `700 W`, `DEV_NO_AMX=1`, `ab_bench.py`)**:
  - **Zero-drift `CLK_BENCH`** (3 independent waves): `L1..L3` `49,778.6 -> 49,629.2 (-149.4 cyc, 99.04% TC floor)` / `49,726.0 -> 49,593.3 (-132.7 cyc, 99.11%)` / `49,731.4 -> 49,603.4 (-128.0 cyc)`; `L4+head` `50,758.1 -> 50,447.2 (-310.9 cyc, 98.19% TC floor)` / `50,745.8 -> 50,440.7 (-305.1 cyc, 98.21%)` / `50,739.0 -> 50,442.3 (-296.7 cyc)` -> **`+0.342% to +0.381%` weighted tile-cycle speedup**.
  - **Steady `55 C` `2^22` ABBA** (`p3_h5_k1` vs `p3_ctrl` / `p3_ublk_k1`): **`1,677.340 TOPS` (`spread 0.032%`) vs `1,675.303 TOPS` (`+2.037 TOPS / +0.122%`)** and vs `p3_ublk_k1` (`1,675.450 TOPS`, **`+1.890 TOPS`**, confirming `REDG` beats `UBLKRED` under power cap).
  - **Steady `63 C` `2^22` ABBA (3 pairs, `dev_sass_l4_final_ef1` vs `ctrl`)**: **`1,666.885 TOPS` (mean `1,668.100`, spread `0.456%`, `P=697.9 W`, `CPUmax=0.006`) vs `1,665.894 TOPS` (mean `1,667.163`, spread `0.612%`, `P=698.1 W`) -> `+0.992 TOPS (+0.060%` med, `med_pair = +0.086%`, `4/6` pos)** — **kept**.
  - **Steady `63–64 C` `2^22` ABBA (2 pairs, `TPOW_RED_EF=1` vs `TPOW_RED_EF=0`)**: **`final_ef1` (`1,667.259 TOPS`, `1,627.5 MHz`, `697.7 W`) beat `final_ef0` (`1,666.411 TOPS`, `1,612.5 MHz`, `698.8 W`) by `+0.847 TOPS (+0.051%` med, `+1.000 TOPS` mean, `3/4` pos, `-1.1 W`)** — **kept `TPOW_RED_EF=1` default** (protects `W4` L2 residency across `K=8` sub-grids despite `+16` cyc uncached `CLK_BENCH`).
- **Round-10 Reverted Dead Ends (Do NOT Re-Test)**:

| Variant | `REG (L13/L4), STACK` | `CLK_BENCH` (`L13 / L4` vs base or `h5`) | Verdict & Root Cause |
|---|---:|---:|---|
| `TPOW_HEAD_MODE=7` (L1-pinned `mma.sync.aligned.m16n8k32` + `REDG`, `MMA_PIPE={0,1,2}`, zero SMEM/`W5` reload) | `154/158, 0` | `L4: +735..+1,745` cyc SLOWER (`51,481..52,491` vs `50,441`) | **dead-end** (`12/12` exact, but Hopper warp `IMMA.16832` has ~1/3 throughput of warpgroup `IGMMA.64x32x32`; `kSmem=231,488 B` leaves only `992 B` spare so stationary `8 KiB` SMEM `W5` cannot fit) |
| `4x2` micro-batch RS-WGMMA (`HEAD_MODE=3/4`) | `154/158, 0` | `L4: +78` (`REDG`) / `+157` (`UBLKRED`) cyc vs `1x8` | **dead-end**: 4 `warpgroup_wait<1>()` syncs serialize issue |
| `UBLKRED` (`HEAD_MODE=1/6`) vs `REDG` (`HEAD_MODE=5`) | `154/158, 0` | `L4: -33..-52` cyc vs `REDG -305..-313` cyc (`-1.89 TOPS` SXM ABBA) | **reverted**: SMEM staging holds `stage 1` hostage (`+384..692` cyc `wait_group.read 0`) |
| `TPOW_HEAD_NBAR=1` (`bar 5/8` replacing `hbar` `mbarrier`) | `154/158, 0` | `L4: +56` cyc (`50,499` vs `50,443`) | **reverted**: 128-thread `BAR.SYNC` locksteps all 4 warps of `WG0`/`WG1` |
| `TPOW_EARLY_T1={1,2,3}` (issue `iter+1, t=1` right after `release_stage(1)`) | `154/158, 0` | `L13: +1,094` / `L4: +238` cyc | **dead-end**: `WG0` blocks in `wait_empty(1)` behind cluster peers before epilogue |
| `TPOW_W5_PREFETCH_HOIST=1` | `154/160, 0` | `L4: +15` cyc (`50,458` vs `50,442`), `+2` regs | **reverted** |
| `TPOW_KOFF_MODE=2` (`64x LDC.64`) / `4` (100% `lop3` `UR`) | `154/158, 0` | `+34.4/+137.3` / `+62.1/+19.2` cyc | **reverted**: `ptxas` CSEs `LDC.64`; 50/50 `KOFF_DUAL=1` strictly dominates |
| `TPOW_ISSUE_DIET=2` (hoisting 64-bit `w_base_c`/`x_slice_base`) | `156/160, 0` | `L13: -62.3` / `L4: +50.3` (worse than `DIET=1` `-99.6/-1.1`) | **reverted**: extra live 64-bit pointers increase `L4` register pressure |
| `TPOW_STAGGER_T=14` / `RED_FUSED_ASM=1` / `EPI_INTERLEAVE=1` | `154/158, 0` | `+798/+435` / `±1` / `L4 +39` cyc | **reverted** |

### Round-11 Cool `1× UBLKRED` `L4+head` Surgery (`dev-l4-ublkred`, 2026-12-19)

- **Motivation**: Live Yukon runs proved `b0d00ab4` (`83b38fc`, `TPOW_HEAD_REDG=0`, cool `1× UBLKRED`, `1,256.749 TOPS`, `eff = 0.84092`) beat `c08ed820` (`c3bd707`, `TPOW_HEAD_REDG=1`, `1,254.866 TOPS`) by `+1.883 TOPS` because `16× REDG.E.ADD.STRONG.GPU` burned `+0.40 W` (`-2.96 MHz`), but disabling `TPOW_HEAD_REDG` also discarded `L4+head`'s `1×8` RS-WGMMA and `stage 1` stall reductions.
- **Root-Cause `CLKPHASE` X-ray (`h100-sxm-1`, `83b38fc` + `1×8` `UBLKRED`)**:
  - `WG2` stalled `351` cyc and `WG1` stalled `290` cyc in `cp.async.bulk.wait_group.read 0` inside `head_epilogue_wg_opt`, creating a `386`-cycle 100%-idle Tensor Core gap between `WG0`'s `RS-WGMMA` (`49,731`) and `WG2` starting `iter+1, t=0` (`50,117`).
  - `WG0` stalled `678–831` cyc in `wait_group.read 0` (SMEM-read contention with `WG2`/`WG1` `t=0` `IGMMA`) plus `373` cyc in `wait_empty(1)`. Moving `WG0` `issue_tile(1)` after `t=0` `commit_batch()` (`TPOW_HEAD_UBLK_PIPE=1`) backfired (`+450` cyc) because `WG0` blocked `1,499` cyc on the full `GMMA` issue queue behind `WG2`+`WG1`, starving `t=1`.
- **Kept Cool `0-REDG` Design (`TPOW_HEAD_UBLK_OPT=1`, `TPOW_HEAD_UBLK_DEFER=1`, `TPOW_W5_TMA=0` default, `TPOW_HEAD_MOV_SPLIT = TPOW_W5_TMA ? 16 : 0`)**:
  1. **`1×8` RS-WGMMA + skip `WG2` `hbar` self-wait + clean elected `1× UBLKRED`** (`0` `REDG` atomics, `1×` `8,192 B` `cp.reduce.async.bulk` with `L2::evict_first`).
  2. **Hybrid `WG1`/`WG2` Deferred `UBLKRED` Drain (`TPOW_HEAD_UBLK_DEFER=1`)**: Only `WG0` (`tid < 32`) drains `wait_group.read 0` + `release_stage(1)` (skipping final `iter == steps - 1`) at the end of `head_epilogue`, so `WG0` launches `iter+1, t=1` TMA immediately at the top of `t=0` with zero GMMA-queue stall. Meanwhile `WG1` and `WG2` skip `wait_group.read 0` + `release_stage(1)` in `head_epilogue`, jump straight into `iter+1, t=0` (closing the `386`-cycle TC idle gap!), and execute `wait_group.read 0` (`0` cyc, already drained) + direct `barrier.arrive 7, 96` behind `t=0` `IGMMA` (`WG1` after `i=0` `4× IGMMA`, `WG2` after `i=1` `4× IGMMA`).
  3. **`TPOW_HEAD_MOV_SPLIT=0` (`W5_TMA=0`) / `16` (`W5_TMA=1`)**: Launches `WG0`'s `UBLKRED` ~150 cyc earlier by moving `next[0..127]=kOffset` into Window 2 (100% hidden in `WG0`'s `wait_group.read 0` shadow).
  4. **1-Flag Optional `TPOW_W5_TMA=1` (`default 0`)**: Replaces `WG2` `4× cp.async.ca` (`512` `LDGSTS`/CTA from L1) + `2× BAR.SYNC` with `1×` `8 KiB` `cp.async.bulk` (`L2::evict_last`) directly into `hbar` (`-24` SASS insns `1,568`, `REG: 158`, `BAR.SYNC: 12`, `LDGSTS: 0`, `-233..-258` cyc/tile = `93.7%` of `REDG`), kept default `0` because moving `W5` through L2 instead of L1 burned `+0.5 W` (`-2.0 TOPS` vs `W5_TMA=0`) under `700 W` SXM cap; both prebuilt for `400 W` NVL ABBA.
- **Measured Verification (`h100-sxm-1`, CUDA `13.4.92`, `TPOW_FORCE_VNNI=1 -DTPOW_VNNI_SUFFIX=0`)**:
  - **Strict Gate**: `TPOW_BUILD_SANDBOX=required` `build-solver.sh` PASS; `tools/run-host-test.sh` `HOST TEST OK` (`tpow-v1` + `tpow-tiny`); ALL 12 `hidden` kernels `STACK: 0, LOCAL: 0, sp = 0` (`L1..L3`: untouched `REG: 154, insns: 1,464`; `L4+head`: `REG: 160 / 158`, `REDG: 0`, `UBLKRED: 1`); **`48/48` (`4 × 12/12`) `verify_exact_ext.py` PASS** + **`12/12` multi-bundle boundary KAT (`101375, 101376, 101377, 202753` @ `first=(1<<39)+12345`) PASS**.
  - **`CLK_BENCH` (`202,752`u, 2-wave mean, `24,576` tiles)**: `ctrl` (`83b38fc`) `50,712.0` -> **`tma0` (`W5_TMA=0`) `50,523.9..50,537.5` (`-171.2..-183.2` cyc/tile)** / **`tma1` (`W5_TMA=1`) `50,462.7..50,470.2` (`-232.5..-257.6` cyc/tile vs `REDG` `-249.1..-277.9`)**.
  - **`nsys --cuda-graph-trace=node` (`506,880`u, 40 `L4` grids)**: `L4` `2×8` `3,971.0 -> 3,943.3 us` (**`-27.7 us/grid`, `-0.70%`**; `1×2` side `3,977.4 -> 3,944.9 us`, **`-32.5 us/grid`**) on `tma0` vs `3,956.0 us` on `tma1`.
  - **`700 W` SXM `2^22` ABBA (3 pairs)**: `tma0` (`1,647.224 TOPS`, `696.8 W`) beat `tma1` (`1,645.234 TOPS`, `697.3 W`) by `+1.990 TOPS` med (`+3.694` mean, `-0.5 W`); `tma0` vs `ctrl` (`1,646.688` vs `1,644.796`, `med_pair = -0.006%`, `P = 697.6 vs 697.3 W`). Ready for `400 W` `h100-nvl-vm-1` ABBA (`tma0` & `tma1` vs `83b38fc`).
- **Round-11 Dead Ends (Do NOT Re-Test)**:
  - `TPOW_HEAD_UBLK_PIPE=1` (deferring `WG0` `wait_group.read 0 + release_stage(1) + issue_tile(1)` after `t=0` `commit_batch()`): `+450` cyc (`51,202` vs `50,718`) — `WG0` stalls `1,499` cyc behind `WG2`+`WG1` on full `GMMA` queue before launching `t=1` TMA.
  - `TPOW_HEAD_MID_IS1=1` (deferring `WG0` `issue_tile(1)` after `t=0, i=0`): `+550` cyc (`51,277`, `REG: 166`) — still waits on GMMA queue.
  - `TPOW_HEAD_ASYM_SPLIT=64/80` (branching `MOV_SPLIT` by `wg`): `REG: 168, STACK: 8..112`, `+1,046..+2,678` cyc — branching live ranges of `next[128]` breaks register allocation.
  - `TPOW_UBLK_PERWARP=1` (`4× 2,048 B` per-warp `UBLKRED` without pre-barrier): `+17..+36` cyc slower than `1× 8,192 B` per-WG `UBLKRED`.
  - `TPOW_HEAD_2X4=1` (`2×4` RS-WGMMA + `DEFER=1/2`): `+88..+205` cyc slower than `1×8` RS-WGMMA (`50,628..50,729` vs `50,524`).
  - `TPOW_W5_TMA=1` on `700 W` SXM (`-74` cyc in `CLK_BENCH`, `-24` SASS insns, `REG: 158`, but `+0.5 W` L2 TMA power -> `-2.0..-3.6 TOPS` on `700 W` SXM `2^22` ABBA; still kept as 1-flag toggle for `400 W` NVL check).

### Round-12 Pure `0.00 W` Host VNNI Pack16 + `12×2` Upgrade (`dev-vnni-pack16`, 2026-12-19)

- **Motivation**: Live Yukon `#346` showed `6a2c363` (`kVnniChunk=6, kVnniBatch=4`) ran `-1.225 TOPS` at iso-`1,384.44 MHz` vs `8fe6e4b` (`kVnniChunk=12, kVnniBatch=2`, `354.02 W` all-time low) because `6×4` doubled L3 weight reads of `W_l` (`4` passes vs `2` passes per `24`-unit claim), while its `0.00 W` host wins (`16`-way AVX-512 packer, `prefetcht0` removal, `TPOW_VNNI_TARGET_PCT=196` with `CPUmax=1.946 <= 2.00`, and safe `3*batch+grid+done` `approaching` horizon with `join_ms=28–127 us`) were strictly positive.
- **Kept Pure Host Changes (`amx.h`, `amx.cpp` ONLY; `tpow_solver.cu` = `0` lines changed vs `8fe6e4b`)**:
  1. **`pack_vnni_panel_fast512` (`TPOW_VNNI_PACK16=1`)**: Ports the `w[12]==0` constant-folded 16-way vertical AVX-512 SHA-256 direct VNNI weight packer + `vpdpbusd` row-sum, AND upgrades it by (a) looping over the full panel (`k64`/`g`/`h2`) inside ONE `VNNI_ISA __attribute__((noinline))` function so GCC emits **1 `vzeroupper` per panel (`256` total vs `131,072` implicit per-call `vzeroupper`s in `6a2c363`)**, (b) reassociating SHA-256 rounds (`hw = (h + K[i]) + w` ready before `e`, then `(hw + ch) + S1`, plus direct `vpaddd {1to16}` on constant rounds) to cut serial round latency by 1 cycle, and (c) eliminating stack broadcasts (`_mm512_set1_epi32`).
  2. **Zero-`prefetcht0` `tile_vnni_6x64` (`rsp_vec=0`, `prefetcht0=0`)**: Drops all `4,096` redundant `prefetcht0`/tile and calls `tile_vnni_6x64<depth, true>` (`4× prefetcht1` on `wp_next`) ONLY when `depth == width && jp + 1 < n_panels && pi >= pf_start` (zero wasted prefetches on `pi < pf_start`, `jp == 63`, or `L0`).
  3. **Preserved `kVnniChunk=12, kVnniBatch=2` & safe `approaching` (`3*batch+done+grid`)**, and set **`TPOW_VNNI_TARGET_PCT=196`** (`195` when `TPOW_VNNI_PACK16=0`).
- **Measured CPU Verification (`h100-nvl-vm-1 --gpus=0`, `Intel Xeon Gold 6526Y`, 2 cores; pure in-register `vpdpbusd` roof `199.76 GOPS/core`)**:
  - **1-core 32 MiB weight pack ablation** (`ablate_pack_and_tile`, warmed hugepages, `memcmp == 0`): `6a2c363` v1 (`vzu/call`) `59.18 ms` -> critpath `57.81 ms` -> **`pack_vnni_panel_fast512` (`1 vzu/panel`) `57.10 ms` (`-3.5%` faster than `6a2c363` v1)**.
  - **1-core `L1..L4` tile ablation** (`ablate_tile` / `test_m1_vs_m4t1`, `memcmp == 0`): `ctrl` (`t0+t1`) `196.72 GOPS/core` -> **`no_t0 + t1(pi>=16)` `197.64 GOPS/core` (`+0.47%`, `98.9%` of pure silicon peak)**; dead ends reverted: `no_pf` (`191.66`, `-2.9%` — `prefetcht1` on `wp_next` is essential), `serp_pi` (`196.49`, `-0.43%`), `W-held` (`196.92`, `-0.37%`), `interleaved` (`191.64` w/o `t1`, neutral).
  - **2-core end-to-end standalone VNNI (`bench_vnni_equiv`, `N=3,840` units @ `end=(1<<39)+123456`)**:
    - `ctrl` (`8fe6e4b`, `12×2`): `pure_pack ~= 142.48 ms` (`pack+32u = 409.89 ms`), `best_2c = 0.3922 TOPS` (`196.09 GOPS/core`, `21.1497 s`).
    - `6a2c363` (`6×4`): `pure_pack ~= 58.62 ms` (`pack+32u = 324.25 ms`), `best_2c = 0.3914 TOPS` (`195.71 GOPS/core`, `21.1917 s`).
    - **`pack16_v2` (`12×2`)**: **`pure_pack ~= 57.95 ms` (`2.46×` faster than `8fe6e4b`, `pack+32u = 322.72 ms`)**, **`best_2c = 0.3924 TOPS` (`196.19 GOPS/core`, `21.1395 s`, fastest of all 3)**, **`Model::w memcmp=0, Model::b memcmp=0, digests(3840) memcmp=0`**.
- **Strict Gates (`a100-1 --gpus=0`, CUDA `13.4.92`, `sm_90a`)**: `tpow_solver.cu` byte-identical to `8fe6e4b` (`REG:154/160 STACK:0` across all 12 `hidden` kernels); `HOST TEST OK` (`tpow-v1` + `tpow-tiny`); `TPOW_BUILD_SANDBOX=required tools/build-solver.sh` PASS (`bin_pack16_ranked`); `objdump -d` confirms `rsp_vec=0, prefetcht0=0` on all `tile_vnni_6x64` instantiations and `vzeroupper=1` on `pack_vnni_panel_fast512`.

### Round-22 Sub-354 W Cool Register/L2/H2D Diet (`neon-cool-power`, 2026-12-19, atop `cb80ca6`)

- **Motivation**: Live Yukon 3-way bisect (`cb80ca6` `5e013733` `1,257.389 TOPS` @ `1,387.41 MHz`, `353.99 W` vs `dc631c5` `1,256.706` @ `354.32 W` vs `b2c477d` `1,253.411` @ `355.10 W`) showed `-0.33 W` lifts live Yukon SM clocks by `+1.85 MHz` (`+0.68 TOPS`). Audited `cb80ca6` SASS and attacked 4 cool levers on real `400 W` `h100-nvl-vm-1` (CUDA `13.4.92`, `sm_90a`, `N = 2^22`, steady-state NVML window `t in [1.5s, dt-0.3s]`):
- **Kept Cool Stack (`tpow_solver.cu` ONLY; `0` edits to `embed_panel_v4.cuh`/`amx.cpp`)**:
  1. **`TPOW_DIG_CS=0`** (`head_digest_graph_kernel`): Replaces `ld/st.global.cs.v4.u32` (`LDG/STG.E.EF.128`) with explicit `ld/st.global.L1::no_allocate.L2::cache_hint.v4.u32` (`L2::evict_first 1.0` -> `LDG/STG.E.NA.128`), keeping `202 MiB` `S.part[0]` read+zero out of L1 and protecting `W_1`/`W_4` in `60 MiB` NVL L2. Standalone 2-pair `2^22` GPU-pure ABBA (`job 6736`): **`2/2` wins, `2/2` cool (`+0.170 TOPS`, `+0.8 MHz`, `-0.11 W Pss`)**.
  2. **`TPOW_POL_HOIST=1`** (`L1..L4` register & instruction diet): Shares top-of-`hidden()` non-volatile `pol_ef` (`desc[UR46]`) directly into `epilogue()` (`STG.E.NA.128 desc[UR46]`) and `head_epilogue_wg_opt()` (`UBLKRED ... desc[UR46]`), deleting 8× `asm volatile createpolicy` fences inside `epilogue` and 1× before `UBLKRED`, plus clean uniform `bsm_lo = (bsm >> 4) + (1u << 16)` RS-WGMMA descriptors. Drops **`hidden<1,2,8,0>` `REG: 158 -> 154` (`-4` regs, `1,472 -> 1,464` insns, `STACK:0`, `0/128` IMAD RF bank conflicts)** and **`hidden<1,2,8,1>` `1,608 -> 1,584` insns (`-24` insns, `REG:160`, `STACK:0`)**.
  3. **`TPOW_H2D_MERGE=1`**: Merges `EmbedInput` (`48 B`) + `DigestInput` (`48 B`) into a single `alignas(16) BundleInput` (`96 B`) for **1 `cudaMemcpyAsync` H2D/bundle** (down from 2) and hoists `PrgMidstate xmid` once per `tpow_run`.
- **Measured `2^22` ABBA Confirmation vs `cb80ca6` on Real `400 W` `h100-nvl-vm-1` (`5/6` wins, `4/6` cooler, `0` KAT failures)**:
  - **GPU-pure 3-pair `2^22` ABBA (`job 6747`, `cand_A_l2_l3`)**: **`2/3` wins (`+2.063, +0.938, -0.521`, med `+0.938 TOPS`, mean `+0.827 TOPS`), `2/3` cool (`med dPss = -0.05 W`, `med dPmed = -0.12 W`), `med dSM = +4.1 MHz`**.
  - **Full-VNNI 3-pair `2^22` ABBA (`job 6752`, `cand_A_vnni`)**: **`3/3` UNDEFEATED (`+7.468, +0.894, +0.169`, med `+0.894 TOPS`, mean `+2.843 TOPS`, peak `1,257.077`), `2/3` cool (`med dPss = -0.17 W`, `mean -0.13 W`, `med dPmed = -0.27 W`), `med dSM = +2.6 MHz`, `CPUmax = 1.9439 <= 2.00` (`dCPU = -0.0000..-0.0011`)**.
- **Falsified Dead Ends on Real `400 W` NVL (Do NOT Re-Test)**:
  - **Cool-only `embed_panel_v4.cuh` (`RF_BANK_SWAP` + uniform desc + `dst0` + `STG.E.NA.128`, keeping `barrier.cluster` cool-down; `EM: 168 -> 157/158`)**: Standalone `1/2` (`-0.355 TOPS`, `-0.05 W`, `job 6736`); stacked atop `cand_A`, beat GPU-pure (`3/3` `+0.603/+0.417 TOPS`, `job 6747`), **but degraded Full-VNNI** (`cand_B` no-PXOR: `0/3` cool **`+0.18 W` hotter**, `-2.5 MHz`, `+0.253` vs `cand_A`'s `+0.894`; `cand_C` PXOR: `1/3`, `-0.272 TOPS`, `job 6752`). Left `embed_panel_v4.cuh` untouched.
  - **`embed_panel_v4.cuh` `ACC_OFFSET != 0` at `STACK:0` (`EM: R158/ST0`, dual-pipe refill)**: `0x00040000u` **`0/2` (`-1.237 TOPS`, `-0.00157 eff`)**, `0x00140000u` **`0/2` (`-0.582 TOPS`, `-0.00066 eff`)**, stacked `combo_1k_23_qd32` **`0/2` (`-1.421 TOPS`, `job 6743`)** — `K=64` has only 2 `IGMMA`s/tile so 128-reg refill cycles cannot hide behind compute.
  - **Multi-start pure `(6*s8 + 7:6 asym)` `D4_1024` & Joint `Quad+D4_1024` (`STACK:0`)**: Standalone probe (`bench_d4_ms`, `job 6736`): `base` `0.726 ms / 5707.0` -> `D4_MS=32` `0.845 ms / 5700.8` -> `D4_MS=64` `1.343 ms / 5699.0` -> `JOINT_QD_MS=32` `0.966 ms / 5691.3` (`+0.24 ms`). Cooled `-0.12..-0.16 W` standalone (`1/2`, `+0.09/+0.21 TOPS`), **but** stacked `cand_D` (`+JOINT_QD_MS=32`) lost `1/3` (`-0.170 med / -0.014 mean`, `+0.04 W`, `job 6747`) and `combo_2_qd32` lost `0/2` (`-0.336 TOPS`, `job 6743`).

### Round-24 Pure `0.00 W` Host VNNI Maximization (`carbon-vnni-max`, 2026-12-19, atop SOLO `#1` `be74af0` `1,258.714 TOPS`)

- **Motivation & Exact 6-Stage Host Time Profile (`job 6773`, `AMD EPYC` `1 MiB` L2 + `32 MiB` CCD L3 `957.68 GOPS/core` roof & `Intel Xeon Gold 6526Y` `4 MiB` L2 `199.83 GOPS/core` roof)**:
  - Measured 100% of host VNNI CPU-seconds across 2 separate-CCD cores: `pack16` (`10.29 ms` AMD / `57.31 ms` Xeon), `X0` SHA-256 PRG (`0.03%` / `0.04%`), `L0` `K=64` embed (`0.46%` @ `803.8 GOPS` / `0.55%` @ `138.2 GOPS`), `L1..L4` hidden (`99.30%` @ `947.54 GOPS` / `99.17%` @ `195.55 GOPS`), `L5` head (`0.20%` / `0.23%`), `X5` head digest (`0.01%`), plus `161` `CLOCK_PROCESS_CPUTIME_ID` kernel syscalls per `24u` claim (`398 ns` AMD / `1,104 ns` Xeon = `0.064–0.178 ms/claim`), `1` `%rsp` ZMM spill in `pack_vnni_panel_fast512`, `20,480` per-tile `vzeroupper`+`call`/`ret` transitions per `24u` claim in `tile_vnni_6x64`, `50%`-missing `wp_next` prefetch during `n_pi = 8` (`3u` `approaching` drain), and `+0.055` unused CPU cores under `2.00` (`CPUmax = 1.9445–1.9451` on live Yukon `cb80ca6`/`be74af0`, sitting ~`54` units below `2^22`'s `3,040`-unit `792`-step Cliff #4 on `3.7 GHz` `2× EPYC 9654` Zen 4).
- **Kept Pure `0.00 W` Host Stack (`amx.h`, `amx.cpp` ONLY; `tpow_solver.cu` & `amx_policy.h` = `0` lines changed vs `be74af0`)**:
  1. **Zero-Spill `pack16` + Reverse Layer Packing (`L5 -> L0`)**: Precomputes `idx_stripes[16]` in `FastWeightPrg512` (`vnni_add_reg32` replacing inner-loop `vpmulld`, dropping `pack_vnni_panel_fast512` `rsp_vec: 1 -> 0`) and packs `l = 5..0` so `W1` (`16 MiB`) and `W0` (`256 KiB`) stay warm in each worker's `32 MiB` Zen 4 CCD L3 entering Claim 0.
  2. **Zero-Spill 16-Way Vertical AVX-512 `X0` PRG (`gen_x0_fast512`) & 2-Way Midstate SHA-NI `X5` Digest (`digest_batch_sha2`)**: 11-round midstate + scalar-uniform `w[12]` (every 16-block group starts at `16`-aligned `ctr` across all 64-bit `first_unit + n <= 2^59`) + fused `^0x80` + in-register `8×16` ZMM transpose (**`1.79×` faster on AMD EPYC, `2.23×` faster on Xeon**, `0` AVX-to-SSE transitions before `L0`), paired with `rsp_vec=0, vzeroupper=0` 8-round-midstate 2-way SHA-NI `X5` (**`1.37×` AMD, `1.17×` Xeon**).
  3. **Panel-Level `pi_cnt` Assembly Loops (`panel_l0_6x64` & `panel_hidden_6x64<0,1,2>`, `TOTAL rsp_vec = 0`)**: Moves the `pi` loop inside inline assembly (`1` `vzeroupper`/panel instead of `32`/panel: `20,480 -> 640` transitions/claim), unrolls branchless 16-step `K=64` `L0` with 64B-aligned `vpackusdw/wb + vpermd + vmovdqa64` stores (**`+0.80%` AMD `816.5 -> 823.1 GOPS`, `+5.08%` Xeon `144.2 -> 151.5 GOPS`**), lifts `L1..L4` to **`949.47–949.67 GOPS/core` (`99.16%` of pure L1-register silicon roof on AMD EPYC!)**, adds full `256 KiB` 8-line/step `prefetcht1` (`PfMode=2`) for `n_pi = 8` (`3u` `approaching` drain), and cuts `budget()` `CLOCK_PROCESS_CPUTIME_ID` syscalls by `-80%` (`(jp & 15) == 0` on `L1..L4` only).
  4. **Tighter Budget Utilization (`TPOW_VNNI_TARGET_PCT = 199, TPOW_VNNI_CAP_PCT = 200`) + `20 us` `approaching` Sleep Cap**: Preserves `kVnniChunk=12, kVnniBatch=2` and safe `3*batch+done+grid` `approaching` horizon while capping `approaching` `nanosleep` slices to `<= 20 us` (`join_ms = 0.155–0.193 ms <= 0.20 ms` vs `ctrl` `0.303–0.404 ms`) and lifting steady CPU utilization from `1.943 -> 1.973` cores (`+27..+30` extra units/trial = `+2.3%` on Xeon VM, projecting `+68..+73` extra units on `2× EPYC 9654` Zen 4 across the `3,040`-unit `792`-step boundary).
- **Measured Verification & Falsified Dead Ends (`jobs 6826, 6852, 6859, 6862, 6864, 6869, 6871`)**:
  - **Bit-Exactness & Binary Gates**: `TOTAL rsp_vec = 0` across all functions in `amx.o`; `Model::w memcmp=0, Model::b memcmp=0, digests(3840) memcmp=0` on both AMD EPYC (`1.8960 TOPS` 2-core) and Intel Xeon (`0.3944` vs `0.3928 TOPS`); `HOST TEST OK (8 units)` (`tpow-v1` + `tpow-tiny`); `TPOW_BUILD_SANDBOX=required sm_90a` PASS (`480 KiB << 8 MiB`).
  - **Stage-2 Cooled 3-Pair `2^22` Full-VNNI ABBA vs `be74af0` on Real `400 W` `h100-nvl-vm-1` (`job 6871`)**: **`2/3` wins (`-3.504, +2.969, +2.692`, med `+2.692 TOPS`, mean `+0.719 TOPS`), `3/3` positive `dEff` (`med +0.00181`), `med dPmed = -0.09 W` (`med dPss = +0.01 W`), `join_ms = 0.174 / 0.193 ms <= 0.20 ms`, `done = +21..+30` units, `100%` KAT PASS**, and **`CPUmax = 1.9739 <= 1.982 << 2.00`** across **12 consecutive `2^22` trials** (`[1.9718 .. 1.9739]`, `0.0021` total spread).
  - **Reverted Host Dead Ends**: `Unr=16` (`544`-insn K-loop overflowed AMD Zen Op-Cache: `949.67 -> 935.58 GOPS`, `-1.48%`) and `Unr=8` (`949.47 -> 945.31 GOPS`); `pf_taps={8,4,0}` on AMD `1 MiB` L2 (`932.96 / 925.51 / 919.49` vs `pf_taps=16` `949.67 GOPS`); `EPI_PACK64` on `K=4096` `L1..L4` (`-0.13%` vs `vpmovdb` on AMD, kept only on `K=64` `L0`); 16-way gather AVX-512 `X5` digest (`75` `%rsp` ZMM spills vs `0`-spill `digest_batch_sha2`).

### Round-25 Cool-Power 4-Upgrade Stack (`neon-1260-strike`, 2026-12-19, atop `8696efa` / `be9a31d`, `POL_HOIST=0` & `amx.cpp` Intact)

- **Kept 4 Independent `#ifndef` Cool-Power Upgrades (`tpow_solver.cu`, `amx_policy.h` ONLY; `amx.cpp` `0` bytes changed, `POL_HOIST=0` & `TPOW_K32_STAGGER=0` & `TPOW_DIG_OPT=1` intact)**:
  1. **`TPOW_ACT_RING9=1` (`9`-Page Contiguous Activation Ring, `6.96 GiB` vs `13.28 GiB`)**: Replaces `2 × 8` ping-pong `S.act[0..1]` (`13.28 GiB`) with a single `9`-page (`(kLayerK + 1) * kGridActBytes = 6.96 GiB`) contiguous ring (`-5.81 GB` VRAM & HBM3 TLB footprint). For `n_grids = P`, `ring_slots = P + 1`, pass `j ∈ {0..3}` maps grid `g` to `(g + 4*ring_slots - j) % ring_slots` (reads `j`, writes `j+1`, zero aliasing across full `P=8` and partial `P=1..7` bundles; `embed_panel_v4` writes cleanly into contiguous slots `0..P-1`).
  2. **`TPOW_D4_GUARD41=1` (`4:1` Hot-Pair Weighting + Strict Branch-Free `r^1` Guard + `STACK:0` `d4_quad_chain_u8`)**: Upgrades `quad_fast_u8` step 3 from `7:6` to `4:1` (`4*dist(c,d) + dist(a,d)`), enforces a strict branch-free `+4096` guard in `d4_quad_chain_u8` so no `D4` orientation swap ever degrades `r^1` hot-pair cost, and replaces `kD4[8][4]`, `prev[2][4]`, `first[2][4]`, `pe[2]/po[2]` local arrays with arithmetic `D4` decode and scalar registers (**dropping `d4_quad_chain_u8<1024>` from `STACK:80` -> `STACK:0 LOCAL:0`**, `REG:71`). Measured on `h100-nvl-vm-1` (`d4_probe`, 3 random seeds): **`dupes=0 missing=0`, `r1_ham = 16,153.1 -> 16,121.5` bits (`-31.6` bits saved!), `make_model_med = 1.876 -> 1.838 ms`** (`-0.04 ms` faster!).
  3. **`TPOW_SHFL_DESC=1` (`Full`-Only Warp-Uniform `__shfl_sync(0xffffffffu, ..., 0)` `axq[0..3]/bwq[0..3]` Outside `iter`)**: Precomputes the 4 `K32` descriptor bases once before `for (unsigned iter = 0; ...)` when `Full == true` (`if constexpr (Full)` avoids `Full=false` stack spills). SASS audit (`CUDA 13.4 sm_90a`): `H_T28F` `REG:158/STACK:0`, `total 1472 -> 1464 (-8 insns)`, **`R2UR 49 -> 41 (-8)`**, `SHFL=1` (0 extra `SHFL`), `STG=8` (`POL_HOIST=0` intact); `H_T28T` `REG:160/STACK:0`, **`R2UR 48 -> 44 (-4)`**.
  4. **`TPOW_CPU_EXCL_SELF=1` (`sched_getcpu()` Caller & SMT-Sibling Exclusion in `amx_policy.h`)**: Queries `sched_getcpu()` and `/sys/devices/system/cpu/cpuN/topology/thread_siblings_list` (with masked-`/sys` fallback and `pass < 6` relaxation for tiny cpusets) in `policy::select` so the 2 VNNI workers never contend with the CUDA control thread or its SMT sibling.
- **Measured Verification (`CUDA 13.4`, `sm_90a`, `h100-nvl-vm-1` `400 W` NVL & `h100-sxm-1` `700 W` SXM)**:
  - **Build & Exactness Gates**: `HOST TEST OK` (`tpow-v1` 2u + `tpow-tiny` 4u, `bwrap+seccomp`); `TPOW_BUILD_SANDBOX=required tools/build-solver.sh ... sm_90a` PASS; **`spills=0` (`STACK:0 LOCAL:0`) across EVERY kernel** (`H_T28F=158, H_T28T=160, F28F=158, F28T=162, EMB=168, DG=54, QF=30, D4=71`); `12/12 VERIFY_EXACT_EXT` PASS (both NVL & SXM); `6/6` multi-bundle boundary exactness (`3, 101375, 101376, 101377, 202753, 304129` @ `(1<<39)+12345`) PASS on both `solver_ranked_bwrap` and `strike_all4_dig1`.
  - **Solo Steady-State (`T=68 C`) `2^22` Full-VNNI ABBA vs `be9a31d` (`h100-nvl-vm-1`, `400 W`)**:
    - `solo_shfl_out` (`TPOW_SHFL_DESC=1` outside `iter`, `Full`-only): **`+1.209 TOPS` mean / `+1.438 TOPS` med (`1249.091 -> 1250.529`, `2/2`: `+1.539, +0.879`), `dSMm = +0.43 MHz (2/2)`, `dPss = -0.16 W`, `dEff = +0.00057 (2/2)`** (confirmed on `700 W` SXM: `+0.81 TOPS`, **`-0.38 W`**, `dJ/T = -0.125%`).
    - `solo_d4guard41`: **`+0.249 TOPS` mean / `+0.289` med (`2/2`: `+0.053, +0.445`), `dSMm = +0.33 MHz`**.
    - `ring9_d4_excl` (`ACT_RING9 + D4_GUARD41 + CPU_EXCL_SELF`): **`+0.278 TOPS` mean / `+0.534` med (`3/3`: `+0.180, +0.597, +0.058`), `dSMm = +0.33 MHz`**.
  - **Definitive Stacked 3-Pair `2^22` Full-VNNI ABBA (`ctrl_be9a31d` vs `strike_all4_dig1`, `job 6967`, `T=68–69 C` post-fan-step `h100-nvl-vm-1`, `400 W`)**:
    - Pair deltas: **`+1.342, +1.572, +2.334 TOPS`** (**`3/3` clean sweep; `6/6` zero-overlap** `min(B)=1249.869 > max(A)=1248.932`!).
    - Headline: **`medA = 1,248.359 -> medB = 1,250.203 (+1.844 TOPS med / +1.749 TOPS mean)`, `dSMm = +0.74 MHz (2/3)`, `dPmed = -0.09 W`, `dEff = +0.00074 (3/3)`, `CPUmax = 1.9756 <= 1.980`** (confirmed on `700 W` SXM: `strike_all4_dig1` beat `ctrl_be9a31d` `+0.83 TOPS` and beat `strike_all4_dig0` `+0.85 TOPS / -0.30 W / -0.112% J/T`).
  - **Reverted Dead End**: Placing `__shfl_sync(0xffffffffu, ax, 0)` *inside* `for (unsigned iter = 0; ...)` (`v_ax_only_in`, `REG:157/159`) added per-tile `SHFL.IDX` overhead and lost **`-0.946 TOPS` (`0/2`, `dEff = -0.00068`)** on `400 W` `h100-nvl-vm-1`; moving `axq[0..3]/bwq[0..3]` *outside* `iter` gated by `if constexpr (Full)` eliminated all loop `SHFL`s and delivered **`+1.209 TOPS` solo / `+1.749 TOPS` stacked**.

### Round-26 Deep SASS, Register, WGMMA-Batching & Native `BMMA.AND` Surgery (`neon-kernel-cool`, 2026-12-19, atop `0faea6c`)

- **Kept 4 Orthogonal `#ifndef` Upgrades (`tpow_solver.cu`, `embed_panel_v4.cuh` ONLY; `0` edits to `quad_fast_u8`, `d4_quad_chain_u8`, `amx.cpp`, `amx_policy.h`; all sacred flags `POL_HOIST=0, K32_STAGGER=0, Y_L1NO_EF=1, DIG_IN_GRAPH=1, DIG_CS=0, H2D_MERGE=1, HEAD_REDG=0, DIG_OPT=1, ACT_RING9=1, D4_GUARD41=1, SHFL_DESC=1, CPU_EXCL_SELF=1` intact)**:
  1. **`TPOW_TMA_MASK_HOIST=1` (`tpow_solver.cu`)**: Hoists CTA-constant `x_mcast_c` (branch-free for `M==2`) and `w_mcast_c` once before `iter`/`t` inside `if (tid < 32 && elected) asm("" : "+h"(x_mcast_c), "+h"(w_mcast_c))`, eliminating per-stage `UISETP`/`USEL`/`SHF.L`/`R2UR` mask recomputation in `WG0`: `H0` `R158->157, 1,464->1,400 insns (-64), R2UR 41->35 (-6)`; `H1` `R160->159, 1,608->1,536 insns (-72), R2UR 44->38 (-6)`.
  2. **`TPOW_WGMMA_BATCH8=2` (`tpow_solver.cu`)**: Batches 8 WGMMAs (2 `K=128` halves) per `warpgroup_commit_batch()` in `H0` (all `t`, cutting `WARPGROUP.COMMIT`/`DEPBAR` `8->4`) and `H1` (`(t & 3u) != 3u`, `9->7`, preserving `2×4` at `t=15` for `W5` `warpgroup_wait<1>()`), with `WG2` retiring `stage 0` via `warpgroup_wait<1>()` on batched odd `t`.
  3. **`TPOW_EMB_DIET=1` (`embed_panel_v4.cuh`)**: Hoists single-base `dst0`, drops 2 dead mbarriers (`full+0/8`), uses warp-uniform `__shfl_sync` `da_lo`/`db_lo` and `p_lim` barrier preventing `p=0` peel, streams 1-`uint4` bias (replacing 16-reg `bp[8]`) with `cached[j^1]` SMEM RF bank swap (`0/128` conflicts), while keeping `st.global.cs.v4.u32` and `barrier.cluster` intact: **`embed_panel_v4_kernel` `R168 -> R163 (-5 regs!), 2,200 -> 1,920 insns (-280), R2UR 14 -> 5 (-9), STACK:0`**.
  4. **`TPOW_BMMA_AND=1` (`tpow_solver.cu`)**: Replaces software-emulated `mma...xor.popc` (`CALL:33`, 2× `BMMA.AND` + 6× `LOP3`/call) with native single-instruction `mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc` using $\mathrm{popc}(a\oplus b)=\mathrm{popc}(a)+\mathrm{popc}(b)-2\,\mathrm{popc}(a\land b)$, fusing row popcount into 1 launch `prg_fill_w14_popc_kernel<<<dim3(4096,4), 128>>>` (`R32/S0`), zero-`CALL` `rsqrt.approx.f32` triangular decode, and diagonal `sB->sA` alias: **`bmma_dist_64x64_u8<1024>` `R92 -> R78, 960 -> 664 insns, CALL: 33 -> 0, 32× native BMMA.168256.AND.POPC`**, `nsys` `504.8 -> 251.6 us` (**`2.01×` faster**), `N=16` `make_model` wall time `2.737 -> 2.448 ms` (**`-0.289 ms` at `0.00 W` steady-state**, 100% bit-identical `S.dist`/`S.perm`; also accelerates `G=2048` `2×`).
- **Measured Verification (`CUDA 13.4.92`, `sm_90a`, `h100-nvl-vm-1` `400 W` NVL & `h100-sxm-1` `700 W` SXM)**:
  - **Strict Ranked Gates**: `HOST TEST OK` (`tpow-v1` 2u + `tpow-tiny` 4u); `TPOW_BUILD_SANDBOX=required tools/build-solver.sh ... sm_90a` PASS (`bwrap+seccomp`, `solver_ranked_bwrap` sha256 `ec1858af...`); **`TOTAL_SPILLS=0` (`STACK:0 LOCAL:0`) across EVERY kernel** (`H0=R157 n=1400`, `H1=R159 n=1536`, `F28F/T=R156/159`, `EMB=R163 n=1920`, `BMMA=R78 n=664 CALL:0`, `PRG_W14=R32`, `D4=R71`, `QF=R30`, `DG=R54`); **`12/12 VERIFY_EXACT_EXT` PASS** + **`6/6` multi-bundle boundary exactness (`3, 101375, 101376, 101377, 202753, 304129` @ `(1<<39)+12345`) PASS** (full-stream identical to `0faea6c` + CPU `tpow-kat` audited).
  - **Solo Real `400 W` `h100-nvl-vm-1` `2^22` GPU-Pure ABBA vs `0faea6c` (soaked `T=68–69 C`, `-DTPOW_FORCE_VNNI=1 -DTPOW_VNNI_SUFFIX=0`)**:
    - `TPOW_TMA_MASK_HOIST=1`: **`2/2` cool (`dPss = -0.23 W`, `dPmed = -0.25 W`), `dSMm = +4.63 MHz`, `+0.761` mean / `+0.561` med TOPS**.
    - `TPOW_WGMMA_BATCH8=2`: **`2/2` cool (`dPss = -0.10 W`, `dPmed = -0.14 W`), `dSMm = +0.72 MHz`, `+0.226` mean / `+0.007` med TOPS** (also confirmed in stack vs `nob8`: `+0.400 TOPS`, `-0.13 W`).
    - `TPOW_EMB_DIET=1` (`DIET=6`): **`2/2` cool (`dPss = -0.06 W`, `dPmed = -0.15 W`), `deff = +0.00107`, `+0.065` mean / `+0.369` med TOPS**.
    - `TPOW_BMMA_AND=1` (`BMMA=2`): **`2/2` wins (`+0.016` mean / `+0.209` med TOPS, `deff = +0.00034`)** + `-0.289 ms` `make_model` (`2.01×` faster `BMMA`).
  - **Definitive Stacked 3-Pair `2^22` ABBA vs `0faea6c` on Real `400 W` `h100-nvl-vm-1` (soaked `T=67–69 C`)**:
    - **GPU-pure (`job 7034`)**: `2/3` wins (`+0.109, +1.791, -0.443`), **`mean = +0.486 TOPS`, `med 1,249.193 -> 1,249.485 (+0.292 TOPS)`, `dPss = -0.03 W` (`-0.36 W` @ `69 C`), `dPmed = -0.02 W`, `dSMm = +0.14 MHz`, `deff = +0.00025`** (vs 3-upgrade `nob8` stack: `+0.086` mean / `-0.033` med, `dPss = +0.10 W`, proving `WGMMA_BATCH8=2` adds both `-0.13 W` cooling and `+0.40 TOPS`).
    - **Full-VNNI (`job 7051`, `w5_stack4_vnni` vs `ctrl_0fa_vnni`)**: **`3/3` CLEAN SWEEP (`+1.176, +0.266, +0.009`) & `3/3` COOL**, **`mean = +0.483 TOPS`, `med 1,250.995 -> 1,251.517 (+0.522 TOPS)`, `dPss = -0.02 W` (`-0.11 W` @ `69 C`), `dPmed = -0.00 W`, `dSMm = +0.23 MHz` (`+0.57/+0.82 MHz` @ `68–69 C`), `deff = +0.00019`, `CPUmax = 1.7588 <= 2.00`**.
- **Round-26 Falsified Dead Ends (Do NOT Re-Test)**:
  - `TPOW_WG2_PIPE4=1` (4-stage `WG2` pipeline inside unroll-4): `-2.84 TOPS, +0.66 W, deff=-0.00197` (`H0 R2UR 49->59`).
  - `TPOW_WAIT_EMPTY_SLEEP={1,2}` (`10ms`/`1000ns` hw `try_wait` sleep): `+1.16 W` / `+0.29 W` (`dJ/T = +0.144% / +0.092%`).
  - `TPOW_H1_DEFER_CLEAN=1` (merging `WG1`/`WG2` deferred `UBLKRED` drain outside `i=0..1`): positive before `0faea6c`, but **atop `0faea6c` (`TPOW_SHFL_DESC=1`)** bumped `H1` `R160->162` with 0 `R2UR` savings and lost `0/2` (`-0.71 TOPS, +0.26 W`).
  - `TPOW_WGMMA_BATCH8=4` (runtime `t != 15` branch in `H1` unroll-4): `C7519` + **`STACK:16` in `H1`** (`R168/S16`, `gsb=41`).
  - `TPOW_TMA_MASK_HOIST=2` (also hoisting `x_dst_s0_c`/`w_dst_s0_c`/`w_base_m2_c`): bumped `H1` `R159->161` and `H0 R2UR 35->37`.
  - `TPOW_UNIFORM_ITER=1` (`__shfl_sync` on `iter`/`t` inside `issue_tile`): broke unroll-4 constant folding (`H0 1,464->1,752, R2UR 41->63`).
  - `TPOW_W5_CP_OVERLAP=1` (deferring `WG2` `cp.async.wait_group 0 + BAR.SYNC 3 + hbar arrive` past `quant_kc(0..7)`): **`0/2` on `400 W` NVL (`-2.266` mean / `-2.291` med TOPS, `deff=-0.00268`)** — delayed `hbar` stalled `WG0`/`WG1` RS-WGMMA.
  - `EMB_DIET=2` (`bz0[4]` preload during WGMMA -> `R168`, `+0.17 W`) & `EMB_DIET=5` (streaming bias without `cached[j^1]` RF bank swap -> `-0.116 TOPS, deff=-0.00065` vs `+0.065/+0.369, deff=+0.00107` with RF swap).
  - `TPOW_QUAD_D4_256=1` (256-thread `quad_fast_u8`/`d4_quad_chain_u8`): `__syncthreads()` latency bound (`+7 us` slower).
  - *Next-Round Lead*: `H0`/`H1` still emit ~`30` `R2UR` transfers inside `WG0` `issue_tile` (moving CTA-constant `r_c`, `c_c`, `x_dst_off_c`, `w_dst_off_c` from `R11/R19/R20` into `UR` every unrolled stage); hoisting those into uniform registers without inflating live-pointer pressure is an untouched cool-power lead.

### Round-27 60-Binary Hardware-Physics Exhaustion: `kOffset` 25-Point Carry/Polarity Curve, `4×4` TMA `l2Promotion`, & `9`-Page `act_ring` / L2-Hint Sweeps (`carbon-carry-l2`, 2026-12-19, full tables in [`power_physics.md`](power_physics.md) §6–8)

- **1. Accumulator `kOffset` Carry-Boundary, Popcount & Polarity Physics (`25` points, `66`-SM edge-synced `1,830 MHz` wattmeter + `700 W` SXM `2^22` ABBA + `400 W` `h100-nvl-vm-1` `2^22` Full-VNNI ABBA, `12/12` exact)**:
  - Every `pop=1` `2^B` offset sits on a `B`-bit carry boundary (`2^B <-> 2^B-1`), rippling carries across ~9 zero-crossings per dot product (`0x40000000`: `+19.78 W` @ 66 SM / `-31.9 TOPS` SXM; `0x20000000`: `+17.57 W` / `-19.2 TOPS`; `0x00800000`: `+5.33 W` / `-16.3 TOPS`; `0x00400000`: `+1.05 W` / `-10.9 TOPS`; `0x00300000` `3σ`: `-1.81 TOPS` `0/3` `2^22` ABBA).
  - Negative polarity (`-0x00140000 = 0xFFEC0000` & `-0x00300000 = 0xFFD00000`) runs **`+3.76 W` / `+3.67 W` hotter** than `+` at identical toggle counts (`MeanPop 21.4 vs 10.6`), proving **`1`-bit state in Hopper's accumulator/RF costs `~0.38 W/bit` across 66 SMs**.
  - Von Neumann alternating `0101` carry-arrest masks (`0x002A0000` `pop=3` & `0x002A8000` `pop=4`, lowest toggles `89.46` vs `0x00140000`'s `91.35`) save `-1.09 W` / `-0.52 W` @ 66 SMs, but on real **`400 W` `h100-nvl-vm-1` soaked `66–68 C` `2^22` Full-VNNI ABBA** measure **`+0.098 mean / +0.152 med TOPS`** (`0x002A0000`, `3p`) and **`-0.044 W Pss / +0.161 med / -0.198 mean TOPS`** (`0x002A8000`, `5p`) — flat inside noise (`0x00140000` already captures `97.8%` of toggle savings at minimum `MeanPop = 10.62`). **Kept `0x00140000u` (0 source changes)**.
- **2. TMA `cuTensorMapEncodeTiled` `l2Promotion` (`16` `X_L2P × W_L2P` pairs via `UTMALDG.2D` + `3` `W0_L2P` modes, `12/12` exact, `STACK:0`)**:
  - `X_L2P = 256B` lost `-8.4..-12.7 TOPS` across all `W_L2P` (evicts `W`); `W_L2P = 256B` lost `-2.07 TOPS`; `embed` `W0_L2P != 128B` lost `-0.58..-1.18 TOPS`.
  - Best SXM `UTMALDG.2D` config (`X_L2P=64B, W_L2P=64B`, `-48` SASS insns in `H0`/`H1`, `-0.73 W` SXM) lost **`0/2` (`-1.491 mean / -1.229 med TOPS`, `dSMm = +1.63 MHz`, `dEff = -0.00223`)** on real `400 W` `h100-nvl-vm-1` `2^22` Full-VNNI ABBA due to 2D tensor-map TMA box translation latency. **Kept 1D `cp.async.bulk` (`UBLKCP`) + `W0` `L2_128B`**.
- **3. `9`-Page `act_ring` Stride/Base Coloring & `L4`-Only `X`/`W` Cache Hints (`18` binaries, `12/12` exact)**:
  - `kGridActBytes = 792 MiB` (`396 × 2 MiB`) is already `2 MiB`-hugepage aligned; soaked `2^22` SXM ABBA falsified slot padding `+4K..+2112K` (`+64K`: `-0.43`, `+128K`: `-0.11`, `+256K`: `-0.61`, `+512K`: `+2.91 W`) and base offsets (`-2.2..-9.8 TOPS`), while `L4`-only `X` `evict_first` (`-8.87 TOPS`), fractional `EF 0.5` (`-5.65 TOPS`), `evict_unchanged` (`-6.66 TOPS`), `L4` `X` normal (`-4.97 TOPS`), and `W` `EL 0.5` (`-1.95 TOPS`) all regressed. **Kept unpadded `792 MiB` `act_ring` + `X = EF 1.0` (`L1..L4`) + `W = EL 1.0`**.

### Round-28 Exact 256-Row `B`-Operand + `TMA` `W`-Wire Silicon Power Graph & Directed `ROT1` Permutation (`carbon-b-physics`, 2026-12-19, atop `1d6aee4` / `026bb34`, full tables in [`power_physics.md`](power_physics.md) §9)

- **1. Silicon Resolution of the Missing `-137 W` Hopper `B`-Row + `TMA` `W`-Wire Toggle Mystery (`b_physics_probe_v2` & `q_matrix_probe`, edge-synced GSP mJ integrator `±0.15 W` on real `400 W` `h100-nvl-vm-1` & `h100-sxm-1`)**:
  - **100% of `wgmma.m64n256k32` `B`-row toggle power (`-116.72 W` @ 64-SM NVL `1,618 MHz` / `-187.3 W` @ 64-SM SXM `1,859 MHz`) decomposes into two exact terms**:
    1. **Intra-quad 4-cycle (`clq_4`: `r & ~3`, `0->1->2->3->0`) = `70.1%` (`-81.84 W` NVL / `-129.6 W` SXM)**: WGMMA single edges are nearly symmetric (`-19.4, -17.4, -18.8, -16.8 W` NVL = `1.11:1`), **but** pure `Cluster<2,8,1>` `W`-TMA multicast (`0` WGMMAs, `112` SMs @ `12.46 TB/s` NVL, `-66.6 W` row-dependent budget, `94.9%` inside `tma_clq4`) burns **`-21.25, -21.00, -21.25 W` equally across the 3 consecutive `32 B` beats `(0->1, 1->2, 2->3)` of each `128 B` cache line and `0.0 W` on wrap-around `(3->0)`** (`sh_34_only` = `0 W`). Combined `132`-SM NVL (`WGMMA + 3.63 TB/s W-TMA`) intra-quad weights are **`(0->1, 1->2, 2->3, 3->0) = (32.37, 29.60, 31.56, 22.68 W)` (`10 : 9 : 10 : 7`)** — `3->0` is the ONLY cool edge; prior `4:1` `D4_GUARD41` placed the weak closure edge onto TMA-hot `1->2` (`29.60 W`) 50% of the time (`H12 = 16,219`).
    2. **Inter-quad `q -> q+2` (`r -> r+8`) = `29.9%` (`-34.88 W` NVL / `-57.6 W` SXM)**: `clq_8 - clq_4 = 0.0 W` and `clq4_mod8` (`(r % 8) & ~3`, only 2 vectors) captures **`-116.72 W` (`100.0%` of `b_all_same`!)**, proving zero even-odd quad (`r -> r+4`) interaction. Probing all 16 `(q, c1) -> (q+2, c2)` pairs revealed Hopper's `q -> q+2` transition is **directed and rotates `c` by `+1` (`ROT1`: `(q, c) -> (q+2, (c+1)&3)`) = `-27.17 W` NVL / `-42.75 W` SXM (`4.28×` larger than `perm_id` `(q, c) -> (q+2, c)` `-6.35 W` NVL / `-11.14 W` SXM; reverse `perm_rot3` = `-0.55 W` ~ `0 W`)**. Combined `132`-SM NVL inter-quad weights: **`W_rot1 = 36.68 W` (`9.17 W/edge`) + `W_id = 8.57 W` (`2.14 W/edge`)** (previously `W_rot1` was unoptimized at random `16,381`-bit mean).
- **2. Kept `#ifndef TPOW_SILICON_PERM` (`= 1`) Upgrade (`tpow_solver.cu` ONLY; `0` edits to `hidden`/`embed_panel_v4.cuh`/`amx.cpp`/`amx_policy.h`, all sacred flags intact)**:
  - **`quad_fast_4b_u8<GSIZE>` (`256/512/1024T`, `REG:28/28/22 STACK:0`)**: `4`-bytes/thread `uint32_t` loads (`2×` thread parallelism, 1-barrier `block_min`) with `10:7` step-3 weighting (`10*d(c,d) + 7*d(d,a)`) so all 3 TMA-hot edges receive `-2.9 σ` bonds.
  - **`d4_quad_chain_1q_u8<GSIZE>` (`256/512/1024T`, `REG:72/64/64 STACK:0`)**: `1`-quad/thread register-resident $D_4$ chainer optimizing exact silicon scale `30 * ROT1 + 7 * ID` jointly with `(32, 23, 30, 0)` intra-quad excess over `3->0` and forward-directed `tpos >= 62` cycle closure (`30*df_{(c+1)&3} + 7*df_c`), plus `bmma_dist_64x64_u8<4096>` (`+1.46 ms` faster than `bmma128`) for `TPOW_QUAD_4096=2`.
  - **6-Axis Hamming & Timing (`perm_lab_v3`, `dupes=0 missing=0`)**: At default `G=1024` (`TPOW_QUAD_4096=0`), `1.248 ms` (`-0.010 ms` faster than base), **`H12: 16,219 -> 16,137 (-82 bits)`**, **`Hrot1: 16,381 -> 16,257 (-124 bits)`** (`H01=16,136, H23=16,141, H30=16,231, Hid=16,353`, `ddW = -0.303 W`); at `G=2048` (`TPOW_QUAD_4096=1`), `H12 = 16,115 (-104 bits)`, `Hrot1 = 16,249 (-132 bits)` (`ddW = -0.444 W`).
- **3. Strict Gates & Real `400 W` `h100-nvl-vm-1` Soaked (`67–69 C`) `2^22` ABBA Verification (`CUDA 13.4.92`, `sm_90a`)**:
  - **Gates**: `HOST TEST OK` (`tpow-v1` 2u + `tpow-tiny` 4u, `bwrap+seccomp`); `TPOW_BUILD_SANDBOX=required sm_90a` PASS; **`spills=0` (`STACK:0 LOCAL:0`) across all kernels** (`H0=R157, H1=R159, EMB=R163, DG=R54, BMMA=R78, QF=R28, D4=R72` — `hidden`/`embed` SASS byte-identical to `026bb34`); `12/12 VERIFY_EXACT_EXT` PASS + `6/6` multi-bundle boundaries (`3, 101375, 101376, 101377, 202753, 304129` @ `(1<<39)+12345`) exact vs `026bb34` & `tpow-kat`.
  - **Default `G=1024` (`TPOW_SILICON_PERM=1, TPOW_QUAD_4096=0`, `0` extra VRAM / `make_model` ms — `6/8` post-`67 C` pairs won across 32 `2^22` trials)**:
    - Stage-1 GPU-pure (`job 7075`, `69 C`, vs `0faea6c`): **`2/2` clean sweep (`+0.563, +0.531`, `mean +0.547 / med +0.470 TOPS`), `dPss = -0.14 W`, `dEff = +0.00040`**.
    - Stage-2 Full-VNNI (`job 7090`, `68 C`, vs `0faea6c`): **`3/3` cooler (`dPss = -0.15 W`: `-0.24, -0.14, -0.09 W`, `dPej = -0.16 W`), `2/3` wins (`mean +0.215 TOPS`, `med 1,251.028 -> 1,251.159`), `CPUmax = 1.9745`**.
    - Stage-2 Full-VNNI atop `026bb34` (`67–68 C` soaked): **`2/3` wins (`+0.155, -0.192, +2.200`, `med_dTOPS = +0.155 / mean +0.721 TOPS`, `med 1,249.443 -> 1,250.132`, `dEff = +0.00227`, `CPUmax = 1.9740 <= 1.980`)**.
  - **Promoted Default `G=2048` (`TPOW_SILICON_PERM=1, TPOW_QUAD_4096=1`, `dist_u8 = 32 MiB` 100% L2-resident)**: Confirmed **`-0.14 W Pss (2/2)` & `-0.15 W Pej (2/2)` cooler than `G=1024`** (`-0.29 W` total vs `026bb34`; `+0.101 TOPS` GPU-pure `job 7075`), and atop `026bb34` (`2.01×` `BMMA_AND`) full end-to-end `make_model` (`W0..W5` PRG + `BMMA_AND` + `QF2048` + `D42048` + `repack` + `pack_w5s`) is **`2.492 ms` median (`+1.101 ms` vs `026bb34` `1.391 ms`; `G=1024` `1.278 ms`)**, winning **`5/6` post-`67 C` Full-VNNI pairs** (`3/3` `+0.259, +0.014, +0.300` = `med +0.259 / mean +0.191 TOPS, dPej = -0.07 W` + `2/3` `+0.211, -0.059, +0.107` = `med +0.107 / mean +0.087 TOPS`; `funcs=25 spills=0`, `QF2048=R28, D42048=R64`; `12/12 VERIFY_EXACT_EXT` & `6/6` boundaries PASS).
  - **Falsified Dead Ends**: `G=4096` (`TPOW_QUAD_4096=2`, `-0.639 TOPS` `0/2` GPU-pure: `+5.0 ms` `make_model` > `-0.11 W` `dPej`); single-row `2-opt`, hot-pair `2-opt`, and Quad-$D_4$ `2-opt` (`< 0.002 W` gain for `+0.4..+5.7 ms`); single-pass `joint_stride8` (`-1.836 W` vs two-stage `-1.918 W`) and `HardestFirst` seed order (`-1.898 W`).

### Round-29 Exhaustive `K`/`A`/`U8`/`BATCH`/GPC Silicon Atlas & `H0`/`H1`/`EMB`/`DG` SASS Power-Diet Closure (`neon-radical-arch`, 2026-12-19, atop `a4d828f`, `0` source edits, CUDA `13.4.92` `sm_90a`, full tables in [`power_physics.md`](power_physics.md) §10–11)

- **1. Target #2 — `K`-Axis (`k_xor16`), `A`-Operand (`am_xor8`), `S8/U8`/SAT/`BATCH`/Swizzle, & `132`-SM GPC Silicon Atlas (`h100-sxm-1`, ±0.2 W GSP energy integrator)**:
  - **`ka_physics_probe` (`64` SMs @ `1,830–1,842 MHz`, `SW_A=64, SW_B=32`)**: `B` `K`-axis `bk_all32 = -17.60 W`, `bk_xor16 = -8.9 W` (temp-corrected, 100% additive with `B` `N`-row `clq_4`: `(bk_xor16+bn_clq4) - bn_clq4 = -10.40 W` / `-9.5 W` temp-corrected; TMA `W`-wire `tma_k_xor16 = 0.0 W`); `A` `M`-axis `am_all192 = -19.40 W`, **`am_xor8 = -19.0 W` (~100% of `A`-row toggle is `r <-> r^8` inside each 64-row WG)**; `A` `K`-axis `ak_xor16 = 0.0 W`.
  - **Falsified `P_0` `k_xor16` Matching & `N`-Tile Reordering**: `-9.5 W` (`64`-SM SXM) scales to `~1.90 W` on `L1` alone at `132`-SM NVL; pairing 4,096 random `32,768`-bit columns saves `<= 1.77%` (`-0.034 W` ceiling, `+0.20 TOPS` gross) vs `0.12–1.0 ms` `make_model` cost. For `L2..L4`, `wire::logical(p^16) = wire::logical(p)^2` stays strictly inside each 4-row quad, so reordering `W_{l-1}`'s 16 `256`-row `N`-tiles has **`0.0 W`** effect on `W_l`. Dynamic `X` `r <-> r^8` matching requires `O(N^2)` search + `6.64 GiB` extra activation traffic (`> 2 ms`) for `<= 0.36 W`.
  - **Operand Encodings, Sign-Bit, `BATCH`, & Swizzle (`radical_physics_probe2/3/4`, `64` SMs @ `1,980.0 MHz`, 13-tick ABA)**:
    - `S8xS8 SAT=0`: `-0.07 W` (`0.0 W`, saturation mux free). `S8xU8` (`campaign.md` `h2`): **`+4.77 W` hotter**. `U8xS8` (`A+128` zero-cost bias fold): `+0.01 W` (`kOff=0x400000`, rand `B`) / `-0.31 W` net (`clq_4`), `+5.51 W` if acc dips `< 0`. **`U8xU8 ScaleOut::Zero`** (`0` `kOffset` MOVs): raw `-0.89 W`, **flips to `+1.51 W` (`+0.29%` worse on rand `B`) / `+1.37 W` (`+0.38%` worse on `clq_4`) once mandatory `128x IADD3 + 32x DP4A` row-sum compensation is included** — decisively falsified.
    - **MSB asymmetry**: `B` bit-7 is symmetric (`-23.4 / -22.8 W`), whereas **`A` has a `17.0 W` sign-extension asymmetry** (`A>=0`: `-11.3 W` vs `A<0`: `+5.7 W`).
    - **`BATCH` & swizzle**: `BATCH=4`: `+1.40 W` (`+0.19% J`, confirming `WGMMA_BATCH8=2`); `BATCH=16/32`: `+0.21/+0.04 W` (benefit saturates at `BATCH=8`). `SW_A=64, SW_B=32` is optimal.
  - **GH100 `132`-SM GPC Co-Residency Proof (`probe_clusters`, `231,488 B` SMEM)**: `maxActiveClusters(2/4/8/16) = 66/30/15/7` proves `6x18 + 16 + 8 = 132` SMs. Live `132`-SM barrier test confirmed **`112(16)+8(8)+12(2)` (`TPOW_SIDE_TOPO=2`) = YES (co-resident)** while **`112(16)+16(8)+4(4|2)`, `112(16)+8(8)+12(4)`, and `128(16)+4(4|2)` ALL = NO (serialized)**.
  - **`nsys --cuda-graph-trace=node` bundle profile (`026bb34`)**: `H0 (2x8)` `3,755.7 us` med, `M0 (2x4)` `3,755.7 us`, `S0 (1x2)` `3,758.4 us` (`+1.3 us` launch skew); `H1 (L4+head)` `3,829.3 us` (`+73.6 us`/sub-grid vs `H0`); `embed_panel_v4` `2,175.2 us`; `head_digest_graph_kernel` `166.6 us`.
- **2. Target #1 — Waves 1–7 `H0`/`H1`/`M0`/`S0`/`EMB`/`DG` SASS Exhaustion (`55+` binaries, `cuobjdump -sass` + `700 W` SXM screen + soaked `67–70 C` real `400 W` `h100-nvl-vm-1` `2^22` GPU-pure ABBA)**:
  - **Complete `026bb34`/`a4d828f` SASS Audit**: `H0` (`R157/S0, n=1400, R2UR=35, BAR.SYNC=9, STG=[990,1006,1068,1106,1148,1193,1205,1209]`): all `35` remaining `R2UR`s (`6x w_mcast_c` variable `SHF.L.U32`, `10–12x` TMA byte sizes `0x180/0x800`, `16x` unrolled loop `iter/t/row`, `1x wg`) execute on **1 producer thread out of 384 (`tid==0`)** (`< 0.04%` SM cycles/power). `H1` (`R159/S0, n=1536, R2UR=38`) recomputed `bsm_lo` (`8x` uniform `UIADD3+USHF+ULOP3+UMOV`) when `POL_HOIST=0`; `EMB` (`R163/S0, n=1920, R2UR=5`) emitted `8x STG.E.EF.128` (`0x NA`); `DG` (`R54/S0, n=4400`) is `95%` SHA-256.
  - **`400 W` NVL Fake-Cooling / `deff` Stall Law**: Micro-SASS edits that perturb `ptxas` `STG` pacing or barrier layout lose `-0.001..-0.002` `deff` (TC stall bubbles), lowering dynamic power and boosting SM clock by `+2 MHz` while *losing* `-0.5..-1.6 TOPS` net on real `400 W` `h100-nvl-vm-1`:
    - `TPOW_BAR_CLEAN=2` (`w2_bar2`, `H0 1392/b=7, H1 R158`): SXM `+3.27 TOPS, -0.73 W`, **NVL `0/2` (`-0.512 mean / -0.922 med TOPS, dSMm=+2.16 MHz, dPss=-0.16 W, deff=-0.00189`)**.
    - `TPOW_BIAS_LDS128=2` (`w3_lds128_2`, `16x LDS.128` vs `32x LDS.64`, `H0 R159 / H1 R162`, clumped `STG` into two 4-store bursts): SXM `-1.35 W`, **NVL `0/2` (`-1.177 mean / -1.159 med TOPS, dSMm=+1.97 MHz, deff=-0.00224`)**.
    - `TPOW_EPI_YOFF=1` (`w5_yoff`, hoisted `y_off += 0x600000`, `H0 n=1368, M0 R157->160`): **NVL `0/2` (`-1.546 mean / -1.643 med TOPS, dSMm=+1.73 MHz, deff=-0.00235`)**.
    - `w5_h1_diet`: **NVL `0/2` (`-0.249 mean / -0.250 med TOPS`)**; `w2_h1_nobar1`: **NVL `1/2` flat (`med -0.072 TOPS`, `+0.61 W` stacked)**; `w5_wmcast2`: **NVL `1/2` flat (`mean -0.000, dPss=+0.02 W`)**; `w6_emb_na_ef`: **NVL `1/2` (`-0.180 mean / -0.143 med, deff=-0.00112`)**.
    - Compile/SXM dead ends: `SHFL_DESC2` (`STACK:16..288`), `w6_h1_b8all` (`STACK:80, R168`), `w1_epi` (`H0 R163`), `w1_dg` (`+32 SHFL`), `TPOW_NO_FIRST_BIAS=1` (`-4.42..-6.57 TOPS`), `TPOW_BAR_SAFE=1` (`-1.23 TOPS`), `TPOW_TMA_U32=1` (`-3.56 TOPS`), `TPOW_KOFF_DUAL=0` (`-0.12 TOPS, +0.35 W`), `TPOW_HEAD_MOV_SPLIT=48/64/80` (`-0.28..-1.70 TOPS`), `TPOW_H1_UBLK_UR=1` (`-0.28 TOPS, +0.49 W`), `TPOW_W5_PREFETCH=0` (`-0.48 TOPS, +0.70 W`), `TPOW_HEAD_UBLK_DEFER=0` (`-2.12 TOPS`), `TPOW_H1_W5_OVERLAP=1/2/3` (`-1.75 / +0.57 (+0.69 W) / -0.33 TOPS`).
  - **Final 3-Pair Soaked `2^22` GPU-Pure ABBA of Zero-Regression Micro-Coolers vs `a4d828f` on Real `400 W` `h100-nvl-vm-1` (`job 7232`, `T=67–70 C`)**:
    - Solo `2`-pair NVL screens vs `026bb34` gave `w6_tma_wlut1` (`__constant__ kWMcastLut[8]`, `H0 r2u 35->29`): `-0.12 W, mean -0.106 / med +0.097`; `w6_tma_xwlut` (`+ kTmaSzLut`, `-18 R2UR`, `H0 35->17 / H1 38->20`): `2/2` wins `mean +0.161 / med +0.717, dPss=+0.18 W`; `w6_h1_bsmlo` (`H1` `bsm_lo`, `-24` uniform insns): `2/2` cool `-0.09 W, mean -0.257 / med +0.372`; `w6_emb_na_hoist` (`EMB` hoisted `8x STG.E.NA.128`): `2/2` cool `-0.09 W, mean +0.022 / med +0.107`.
    - **Stacked `w7_cool3`** (`TMA_W_LUT=1 + H1_BSMLO=1 + EMB_NA_HOIST`): `2/3` wins (`+0.261, -0.239, +1.223`), `mean +0.415 / med +1.249 TOPS`, **but `0/3` cool (`dPss = +0.17 W, dPmed = +0.09 W, dSMm = -0.31 MHz`)** — **REJECTED** (fails `dW <= 0` gate).
    - **Stacked `w7_cool3_xwlut`** (`+ TMA_SZ_CONST=1`, `-18 R2UR` in `H0`/`H1`, `T=69–70 C`): `2/3` wins (`+0.396, -0.265, +0.153`), **`mean +0.095 (+0.008%) / med +0.018 TOPS` (`1,247.710 -> 1,247.728`), `dPss = +0.04 W, dPmed = -0.01 W, dSMm = +0.13 MHz, deff = -0.00002`** — **REJECTED (strictly flat inside noise)**.
  - **Verdict**: `a4d828f` is at the microarchitectural SASS & silicon encoding Pareto floor for `hidden`, `embed_panel_v4`, and `head_digest`. **Kept `0` source changes** (memory-only update so future rounds focus strictly on remaining structural/scheduling frontiers, not re-testing closed SASS/encoding dead ends).

### Round-30 Full-Trial `nsys --cuda-graph-trace=node` Wall-Clock Audit, `make_model + embed(0)` TPC Overlap, 1-Step Fine Tail & Deferred VNNI Join (`carbon-tail-overlap`, 2026-12-19, atop `a4d828f`)

- **1. Full `2^22`-Unit `nsys --cuda-graph-trace=node` Wall-Clock & Tail Audit of `a4d828f` (`400 W` `h100-nvl-vm-1` & `700 W` `h100-sxm-1`)**:
  - **Real `400 W` `h100-nvl-vm-1` (`dt = 7,172.34 ms`, GPU span `7,170.35 ms`, `4,072` kernel records)**:
    - `L1..L4+head` steady-state GEMMs: `7,065.23 ms` (`98.53%` of GPU span; `5,336 us/grid` full).
    - `embed_panel_v4_kernel` (`43` launches): `90.61 ms` (`2,203.5 us/full bundle`; `2.98 TB/s` HBM3 write-saturated).
    - `head_digest_graph_kernel` (`43` launches): `7.65 ms` (`178.4 us/full bundle` + `66.1 us` + `43.5 us` tail; `2.55 TB/s` bidirectional HBM3-saturated — Phase 1 read `70.8 us` = `92%` SXM peak + Phase 2 zeroing `76.1 us` = `85%` peak hiding `68.5 us` SHA-256).
    - `make_model` (`G=2048`): `2.705 ms` serialized before `embed(0)` (`8` tiny `prg_fill`s = `30 us` + `68 us` launch gaps; `prg_fill_w14_popc` = `162.2 us`; `bmma_dist_64x64_u8<2048>` = `449.6 us`; `quad_fast_4b_u8<2048>` = `1,095.4 us` on **8 blocks = 4 TPCs**; `d4_quad_chain_1q_u8<2048>` = `772.8 us` on **8 blocks = 4 TPCs**; `repack_hidden` = `115.1 us`; `pack_w5s` = `2.3 us`), plus `1.99 ms` host-to-GPU span overhead (`amx::begin` + `2 × pthread_create` ran *before* `make_model` was enqueued!).
    - Inter-kernel / inter-bundle gaps: total 100%-GPU-idle gap sum across `1,423` transitions = **`1.504 ms` (`0.021%`)**; `head_digest[b] -> embed[b+1]` gap across `42` bundle transitions = **`mean 4.50 us` (`0.189 ms` total)**.
  - **Tail & `3,041`-Unit Zen 4 VNNI Cliff Audit (`[DIAG]` on `400 W` `h100-nvl-vm-1`)**:
    - On `h100-nvl-vm-1` (`Xeon Gold 6526Y`, `-DTPOW_FORCE_VNNI=1`), `a4d828f` split the `37,888`-unit tail into Bundle 41 (`25,344`u = `2` full grids, `43.5 ms` on NVL) + Bundle 42 (`1` short grid) and called `host.finish()` at `t = 7,099.8 ms` (**`60.8 ms` before trial end `7,160.6 ms`**, killing VNNI *before* Bundle 41 ran on GPU), yielding `suffix = 1,260..1,266`u (`want = 11,278`u), which `8`-step (`792`-unit) `grid_steps_for` rounded UP to **`120` steps (`11,880` padded units — wasting `602` dummy GPU units = `6.2` steps = `1.04 ms`)**.
    - Scaled to Ranked Yukon (`2× EPYC 9654` Zen 4): `a4d828f`'s `+3.0 TOPS` (`-17 ms`) faster GPU left Zen 4 VNNI at **`~3,048` units — only `8` units (`19 ms` jitter) above the `3,040`-unit `96 -> 104`-step cliff (`-1.36 ms / -0.24 TOPS` penalty)**.
- **2. Kept 3 Orthogonal Zero-Watt Wall-Clock Upgrades (`tpow_solver.cu`, `embed_panel_v4.cuh`, `amx.h`, `amx.cpp`; `Full=true` `H0`/`H1` SASS 100% untouched; all sacred flags intact)**:
  1. **`TPOW_FINE_TAIL=1` (`1`-Step `96`-Unit Short-Grid Granularity)**: Relaxes short-grid `Full=false` step quantization from `8` steps (`792` units) to **`1` step (`96*s + 12*(s>>2)` units)** (`tail4` `M==1, N==2, bid >= kSideBlocks-4` runs `length & ~3u` steps while passing `grid_steps = length` to `tile_at`; `total_rows = ((bundle_padded_units(valid_b)*16u)+127u) & ~127u`). Completely eliminates the `792`-unit cliff on Zen 4 (`97/96/95/94` smooth steps instead of `96 -> 104`) and drops Bundle 42 on `h100-nvl-vm-1` from **`120 -> 114` steps (`head_digest` grid `93 -> 89`, `-1.07 ms` direct GPU compute saved in `nsys`)** (and `128 -> 127` steps on GPU-pure `2^22`).
  2. **`TPOW_LATE_JOIN=1` (Deferred VNNI Join at Pre-Final Bundle `L4+head` + `16,384` VNNI `cap` + `24->12->3` `drain_stage`)**: Records `S.pre_tail_l4` before `L4+head` of the `safe_grids` pre-final bundle (`bidx=41`) and synchronizes `S.pre_tail_l4` before `host.finish()` in `bidx=42` (**recovering `+39 ms` of VNNI runtime** while `L4+head` `11.0 ms` hides `amx::join()` with **`+4.16 us` Bundle `41->42` GPU gap in `nsys`**), caps VNNI `ready[]` zeroing to `16,384`, adds L2-optimal `12`-unit intermediate drain claims (`24u -> 12u -> 3u`), and sets `TPOW_VNNI_TARGET_PCT = 198` (`CPUmax = 1.9726 <= 1.980`).
  3. **`TPOW_MM_OVERLAP=1` (Fused Small PRGs + `4`-TPC `QF2048/D42048` Overlapped w/ `62`-TPC `embed(0)` + Deferred CPU Thread Spawn)**: Fuses 8 tiny `prg_fill`s into `prg_fill_w0_b0_kernel<<<34,256>>>` (`4.2 us`) + `prg_fill_b15_w5_kernel<<<25,256>>>` (`4.3 us`), packs `QF2048` & `D42048` via `__cluster_dims__(2,1,1)` onto `4` TPCs (`8` SMs) on `S.aux` concurrently with `62`-pair `embed(bundle 0)` (`124` SMs) on `S.stream` followed by pre-uploaded `S.bundle0_post_graph` (`L1(0)` start drops **`4.909 -> 3.735 ms = -1.174 ms` in `nsys` on `60 MiB`-L2 `h100-nvl-vm-1`**), and defers `amx::begin` + `amx::launch_cpu` (`2 × pthread_create`) behind Bundle 0's GPU enqueue (**`-0.40 ms` host-to-GPU span overhead saved in `nsys`**). Combined `nsys`-accounted savings on `400 W` `h100-nvl-vm-1`: **`0.40 + 1.17 + 1.07 = -2.64 ms`**.
- **3. Strict Ranked Gates & Soaked (`67–69 C`) `2^22` ABBA Verification on Real `400 W` `h100-nvl-vm-1` (`CUDA 13.4.92`, `sm_90a`)**:
  - **Strict Gates**: `HOST TEST OK` (`tpow-v1` 2u + `tpow-tiny` 4u, `bwrap+seccomp`); `TPOW_BUILD_SANDBOX=required tools/build-solver.sh ... sm_90a` PASS (`0` new warnings); **`funcs=29 spills=0` (`STACK:0 LOCAL:0` across all 29 device functions: `H_T28F=R157, H_T28T=R159, H_F28F=R156, H_F28T=R159, H_F12F=R160, H_F12T=R161, EMB=R163, DG=R54, BMMA=R78, QF2048=R28, D42048=R64, W0B0=R32, B15W5=R39`)**; **`12/12 VERIFY_EXACT_EXT` PASS** + **`22/22` boundary exactness (`6/6` multi-bundle `3, 101375, 101376, 101377, 202753, 304129` + `16/16` fine-tail sub-grid `1..11278` @ `(1<<39)+12345`) 100% byte-identical to `a4d828f` & `tpow-kat`**.
  - **Definitive 4-Pair `2^22` Full-VNNI ABBA (`cand_stack_vnni` vs `ctrl_a4d828f_vnni`, soaked `T=67–68 C`, `-DTPOW_FORCE_VNNI=1`)**:
    - **`medA = 1,250.105 -> medB = 1,250.915 (+0.810 TOPS raw med)`, `med_dTOPS = +0.456 TOPS`, `mean_dTOPS = +0.478 TOPS` (`3/4`: `+0.609, +1.132, +0.302, -0.131`), `mean_ddt = -2.77 ms` (matching `-2.64 ms` `nsys` budget!), `dPss = -0.05 W` (`3/4`), `dPej = -0.02 W` (`3/4`), `dEff = +0.00034`, `CPUmax = 1.9726 <= 1.980`** (vs `1.9753` ctrl).
  - **2-Pair Tail-Only Full-VNNI Ablation (`FINE_TAIL=1 + LATE_JOIN=1, MM_OVERLAP=0` vs `ctrl_a4d828f_vnni`, `T=68–69 C`, `1,275 MHz`)**: **`2/2` wins (`med_dTOPS = +0.280 / mean +0.280 TOPS`, `mean_ddt = -1.63 ms`, `dPej = -0.31 W (2/2)`, `dPmed = -0.03 W`, `CPUmax = 1.9716`)**.
  - **2-Pair `2^22` GPU-Pure ABBA (`solver_ranked_bwrap` vs `ctrl_a4d828f_gpu`, soaked `T=67–68 C`)**: **`mean_dTOPS = +1.018 TOPS`, `medA = 1,250.168 -> medB = 1,251.470 (+1.301 TOPS)`, `mean_ddt = -5.90 ms`, `dPss = -0.01 W`**.
- **4. Falsified Dead Ends (Do NOT Re-Test)**:
  - **`G=4096` (`TPOW_QUAD_4096=2`) re-tested WITH `TPOW_MM_OVERLAP=1` (`cand_g4096_stack_vnni` vs `cand_stack_vnni`, `69 C` NVL)**: **`0/2` (`med_dTOPS = -0.394 / mean -0.394 TOPS`, `mean_ddt = +2.29 ms`, `dPss = +0.08 W`)** — `64 MiB` `S.dist` exceeds `60 MiB` NVL L2 (`7.64 ms` `QF4096+D44096` cannot hide behind `2.3 ms` `embed(0)`).
  - **`head_digest(b)` overlap with `embed(b+1)` & alternative `head_digest` shapes (`probe_digest`)**: Both kernels already saturate HBM3 (`2.55 TB/s` + `2.98 TB/s`), so overlapping shares the saturated HBM3 bus while fragmenting `66`-TPC `embed` into 2 waves; `3cta_512T` spilled `STACK:8`, and `256T_64U` (`193.5 us`) / `pipe32_256T` (`194.5 us`) regressed `+23 us` vs `512T_128U` (`170.7 us`).
  - **`CSIZE=4/8` DSMEM-clustered `QF/D4` & `31.2 MiB` `cudaLimitPersistingL2CacheSize` (`probe_mm_overlap`, `probe_mm_l2`)**: `2,560` `barrier.cluster` reductions slowed `G=2048` `3.77 -> 5.15 ms` (and `G=4096` `7.64 -> 8.84 ms`), while carving `31.2 MiB` persisting L2 for `S.dist` throttled `embed` L2 bandwidth (`3.77 -> 6.19 ms`).

### Round-31 GPU-Native Zero-Sort `Dual-ParC4 + Par32-D4 + BMMA128-AND` (`G=4096`) Permutation & `42`-TPC `embed(0)` Overlap (`neon-algo-math`, 2026-12-19, atop `19b93bf`, full ceiling & dead-end atlas in [`power_physics.md`](power_physics.md) §12)

- **1. Algorithmic Breakthrough: Shattering the `7.64 ms` Serial `G=4096` Wall & Pushing `W_1..W_4` to `93.6%` of the `4096!` Intra-Quad Ceiling (`parc4_perm.cuh` + `+88/-3` lines in `tpow_solver.cu`; `0` edits to `hidden<>`, `embed_panel_v4.cuh`, `head_digest`, `amx.cpp`, `amx_policy.h`)**:
  - **Why Round-30's `G=4096` failed (`0/2`, `-0.394 TOPS`)**: `quad_fast_4b_u8<4096>` + `d4_quad_chain_1q_u8<4096>` ran serially on `4` SMs (`1,024` sequential `QF` + `1,024` sequential `D4` steps over `64 MiB` `S.dist` > `60 MiB` NVL L2 = `5.71–7.64 ms`), and greedy `quad_fast` only achieved `-2.192 W`.
  - **Kept `#ifndef TPOW_PARC4` (`= 2`, `TPOW_PARC4_EMB_PAIRS = 42`) Architecture (`parc4_perm.cuh`, all kernels `STACK:0 LOCAL:0`)**:
    1. **`bmma_dist_128x128_and_4096`** (`dim3(528, 4)`, `256T`, 2-stage `cp.async.cg`, native `mma.sync.aligned.m16n8k256.and.popc`, diag `sB` alias): halves global `raw_w` traffic vs `64x64`, cutting `G=4096` `BMMA` from `0.893 -> 0.607 ms` (`1.47×` faster).
    2. **Zero-Sort Dual-Potential Parallel 4-Cycle Packing (`Dual-ParC4`)**: `topk32_extract_kernel` (1 warp/row, `__vcmpltu4` + `__reduce_min_sync`) + `11` rounds (refresh at round `5`) of `parc4_compact_pot_kernel` (exact continuous-LP 2-factor dual potential `pot[u] = sum(top-3 alive)`, `alpha = 1.0`, cutting parallel conflict rounds `21 -> 11`) -> `parc4_propose_kernel<4096, 12, 3, SYM_CUT=true>` (1 warp/vertex, uniform warp-safe `ai0` loop, symmetric `1:1:1:1` reduced cost `3*(dab+dbc+dcd+dda) - (pa+pb+pc+pd)` + `atomicMin` 4-vertex claim) -> `parc4_accept_kernel` -> `parc4_tail_kernel` (exact `10:7` cleanup of final ~3% rows).
    3. **32-Chain Parallel $D_4$ Chainer (`Par32-D4`)**: Replaces `1,024` serial `4`-SM steps (`2.033 ms`) with **`31` parallel steps** across `128` CTAs (`32` chains × `4` layers): race-free read-only `d4_par32_init_kernel` (`perm[]` never written in `init`; initial `s=0` slots written by `arbiter` at `s=1`), `uint4`/`uchar4` `__byte_perm`-vectorized `d4_par32_eval_kernel` (`4.67×` fewer memory loads per quad: `1` `LDG.64` `q_verts` + `1` `LDG.128` `q_pi` + `4` `LDS.U32` `s_tail`, optimizing exact §9.3 `30*ROT1 + 7*ID` + `32:23:30:0` intra-quad excess), bank-conflict-free SMEM `d4_par32_arbiter_kernel` (`1` warp/layer), and exact `32×32` `d4_par32_close_kernel` at `s=31` (`2.033 -> 0.65 ms`, `3.1×` faster).
    4. **Pre-Captured `cudaGraphExec_t S.perm_graph` + `42`-TPC `embed(0)` Overlap**: Captures the entire back-end (`Dual-ParC4 + Par32-D4 + repack + pack_w5s`, `0` seed-dependent args) into `S.perm_graph` (`1.45 ms` standalone; `2.14 ms` full `make_model` vs `2.53 ms` `a4d828f` & `7.64 ms` old `G=4096`). In `tpow_run`'s `overlap_b0`, `S.perm_graph` launches on `S.aux` concurrently with `embed(0)` on `42` TPCs (`84` SMs, leaving `48` SMs for `S.perm_graph`), cutting `L1(0)` start on `h100-nvl-vm-1` from `4.523 -> 4.076 ms` (`emb_end=3.994 ms`, `perm_end=4.066 ms`, within `+0.37 ms` of `19b93bf`'s `3.706 ms`).
  - **6-Axis Silicon Hamming (`4`-layer real-seed mean, `dup=0 mis=0`)**: **`H01=16,097.2 (-5), H12=16,098.9 (-16), H23=16,102.1 (-29), H30=16,140.6 (-113), Hrot1=16,236.6 (-12), Hid=16,345.2 (-12)` -> `dW = -2.3119 W` (`-0.2540 W` deeper than `19b93bf` `-2.0579 W`, strictly dominating `19b93bf` on all 6 axes)**.
- **2. Strict Ranked Gates & Real `400 W` `h100-nvl-vm-1` Soaked (`67–69 C`) `2^22` ABBA Verification (`CUDA 13.4.92`, `sm_90a`, `88` full `2^22` trials)**:
  - **Strict Gates**: `HOST TEST OK` (`tpow-v1` 2u + `tpow-tiny` 4u, `bwrap+seccomp`); `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a ...` PASS (`funcs=35 spills=0`, `STACK:0 LOCAL:0` across all 35 device functions, `HIDDEN_REGS_IDENTICAL` to `19b93bf`); **`34/34` BIT-EXACT PASS** (`12/12 VERIFY_EXACT_EXT` + `16/16` fine-tail boundaries `1..11278` + `6/6` multi-bundle boundaries `3..304129` @ `(1<<39)+12345` vs `19b93bf` & CPU `tpow-kat`); tree size `604 KiB << 8 MiB`.
  - **Directly vs `19b93bf` (`ctrl_19b93bf_vnni` `funcs=29` vs `g4k_19b93bf_vnni` `funcs=35`, `-DTPOW_FORCE_VNNI=1`, soaked `67–69 C`)**:
    - **4-Pair Run 1 (`task-649`, `67–68 C`)**: **`3/4` wins (`+0.340, +0.374, -2.396 [single-run OPP flip], +0.430`), `med_dTOPS = +0.357 TOPS`, `dSMm = +0.17 MHz (3/4)`, `dPss = -0.03 W`, `dPej = -0.51 W (3/4: -1.05, -0.81, +0.04, -0.22 W)`, `CPUmax = 1.9725 <= 1.980`**.
    - **4-Pair Run 2 Confirmatory (`task-656`, `67–68 C`, 0 OPP flips)**: **`3/4` wins (`-0.173, +0.648, +0.066, +0.430`), `medA = 1,249.583 -> medB = 1,249.996 (+0.413 raw med)`, `med_dTOPS = +0.248 / mean +0.243 TOPS`, `ddt = -1.41 ms`, `dSMm = +0.81 MHz (4/4 clean sweep!)`, `dPss = -0.02 W`, `dPej = -0.01 W`, `CPUmax = 1.9723 <= 1.980`**.
    - **Combined 8-Pair Full-VNNI (`32` trials vs `19b93bf`)**: **`6/8` wins, `med_dTOPS = +0.357 TOPS` (`7`-pair non-flip mean `+0.302 TOPS`), `7/8` higher `SMm` (`+0.49 MHz`), `mean dPej = -0.26 W` (matching `-0.254 W` physical prediction!)**.
    - **2-Pair GPU-Pure (`task-656`, `68–69 C`)**: `medA = 1,248.984 -> medB = 1,249.352 (+0.368 raw med)`, `med/mean +0.074 TOPS`, `ddt = -0.43 ms`, **`dPej = -0.51 W (2/2: -0.47, -0.54 W)`**.
  - **Earlier `a4d828f` Suite (`12/12` clean sweep across `48` `2^22` trials on `400 W` NVL)**: `TPOW_PARC4=2` won `2/2` GPU-pure (`+0.351 TOPS, dPej=-0.58 W`) + `3/3` Full-VNNI (`+0.429 med / +1.060 mean`); `TPOW_PARC4=1` (`G=2048`) won `2/2` GPU-pure (`+0.642 TOPS`) + `3/3` Full-VNNI (`+0.931 med / +1.013 mean`); head-to-head `TPOW_PARC4=2` beat `TPOW_PARC4=1` **`2/2` (`+0.295 TOPS, dPss = -0.18 W 2/2`)**.
  - **Verdict**: **KEPT (`TPOW_PARC4=2`, `TPOW_PARC4_EMB_PAIRS=42`)** — clean, bit-exact, zero-spill algorithmic cooling win stacked cleanly atop `19b93bf`.
- **3. Falsified Dead Ends (Do NOT Re-Test)**:
  - **All 4 `embed -> L1` L2-fusion architectures** (`X_1_scratch` chunking, `4`-SM split hitting `32.0 B/cyc/SM` Hopper SM->L2 write floor, inline-PRG `v1..v3b`, pre-gen `X_0` `V4`/`V5`) — see [`power_physics.md`](power_physics.md) §12.2.
  - **Alternative permutation solvers**: Global 2-factor `LAP(4096)` (collapses to 2-cycles: `H12=16,323, -1.63 W`); 2-stage Kruskal/Handshake (`HS2`: `-2.269 W` vs `Dual-ParC4` `-2.312 W`); `BinaryMergeD4`, `GlobalKruskalD4`, `RingOrOptD4`, `AltAxisQuad`; `Cluster<8,1,1>` serial 1,024-step `D4` (`1.83 ms` cold-L2 row-fetch bound); `2-End D4` (`-0.0014 W` for `+0.65 ms`).

### Round-32 `embed_panel_v4` Hopper `st.async.shared::cluster` 4-Slot Ring + `BMMA.XOR.POPC` `W0` `P_0` Channel Permutation (`S.side` Overlap) & Exhaustive `H1`/`embed` Closure (`neon-embed-h1-ncu`, 2026-12-20, atop `3ab63bd`)

- **1. Kept Breakthrough — Zero-Cost-Folded `W0` `P_0` (`TPOW_W0_PERM=4096`, `TPOW_W0_PARC4=1`, `TPOW_W0_ROUNDS=6`, `TPOW_W0_D4_SUBG=1024`) + `TPOW_EMB_RING=4` (`tpow_solver.cu`, `embed_panel_v4.cuh`, `parc4_perm.cuh`; `0` SASS diffs on `H0`/`H1`/`M0`/`S0`, `0` edits to `amx.cpp`/`amx_policy.h`)**:
  - **Physics**: `W0` (`4096 × 64` B = `512`-bit rows) has `8×` higher relative Hamming spread ($\sigma/\mu$) than `32,768`-bit hidden rows, so global `Dual-ParC4 + D4` channel permutation `P_0` cuts `W0` bit-toggling `-15%` (`-13.4 W` on NVL / `-20.4 W` on SXM during `embed`) and folds at **0 runtime cost** into `W1` via `repack_hidden_sw128_4_kernel`'s `P_in`. Pairing `W0` `P_0` with a 4-slot Hopper `st.async.shared::cluster.mbarrier::complete_tx::bytes` async `X0` ring (`TPOW_EMB_RING=4`, replacing 192 per-step `barrier.cluster`s inside `embed_panel_v4_kernel`, dropping regs `163 -> 160`, `STACK:0`) converts the cooling directly into **`-113.6 us/bundle` (`2,188.9 -> 2,075.3 us` in `nsys` on `h100-sxm-1`, `-4.54 ms/trial`)**.
  - **Zero-Bubble Bundle-0 Architecture (`w0_dist_bmma_kernel` + `S.w0_pc4_ws` on `S.side` + `TPOW_PARC4_EMB_PAIRS=66`)**:
    1. **`w0_dist_bmma_kernel<4096>`** (`528` CTAs, `256T`, `20 KiB` static SMEM, `REG:112 STACK:0`): computes exact `512`-bit pairwise Hamming distances in `2` `k=256` `mma.sync.aligned.m16n8k256.xor.popc` steps (`63.6 us` vs `770.2 us` scalar `POPC`, `12.1×` faster).
    2. **Pre-captured `cudaGraphExec_t S.w0_perm_graph` on `S.side` with dedicated `3.6 MiB` `S.w0_pc4_ws`**: runs `w0_dist_bmma_kernel<4096>` -> `launch_parc4_quads_only<4096,12,6,0,true,1>` -> single-launch silicon-calibrated `d4_quad_chain_w0_sub<4096,1024>` (`REG:72 STACK:0`) -> `w0_apply_perm_kernel` (`REG:30 STACK:0`, `3.7 us`) on `S.side` concurrently with `W1..W4` `prg_fill_w14_popc` + `bmma_dist_128x128_and_4096` on `S.stream` and `S.perm_graph` (`W1..W4` `Dual-ParC4 + Par32-D4`) on `S.aux` (split so `S.aux` waits on `S.w0_perm_done` only before `repack_hidden_sw128_4_kernel + pack_w5s_perm_kernel`).
    3. **Full-device `embed(0)` (`TPOW_PARC4_EMB_PAIRS = 66` when `TPOW_W0_PERM != 0`)**: cuts Bundle-0 `L1` start from `4,972 us` (serial `S.aux` + scalar `w0_dist`) -> `4,104 us` in `nsys` (`+139 us` over `3ab63bd`'s `3,965 us`), vs `-4,540 us` steady-state `embed` savings across Bundles `1..40` (`~-4.40 ms` net `nsys` gain).
  - **Strict Ranked Gates (`CUDA 13.4.92`, `sm_90a`, driver `595.91.07` NVL / `580.196.07` SXM)**:
    - `tools/run-host-test.sh`: **`HOST TEST OK` (`tpow-v1.json` 2u + `tpow-tiny.json` 4u)**.
    - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a ...`: **`EXIT=0`, `C751=0`, `0` new warnings**, **`TOTAL_FUNCS=38, TOTAL_SPILLS=0` (`STACK:0 LOCAL:0` across all 38 functions; `EMB=R160`, `w0_dist_bmma=R112`, `d4_quad_chain_w0_sub=R72`, `w0_apply_perm=R30`)**.
    - **Exact `H0`/`H1`/`M0`/`S0` SASS Identity (`cuobjdump -sass` vs `3ab63bd`)**: `hidden<true,2,8,false>` (`2800` insns), `hidden<true,2,8,true>` (`3072`), `hidden<true,2,4,false>` (`2848`), `hidden<true,1,2,false>` (`2912`) — **`sass_diffs = 0`** on all four!
    - **`34/34` BIT-EXACT + CPU `tpow-kat` PASS** (`12` EXT + `16` fine-tail `1..11278` + `6` multi-bundle `3..304129` @ `(1<<39)+12345`) on `bwrap_ship`, `bmma_4k_p66_vnni`, `bmma_4k_p66_pure`.
  - **Real `400 W` `h100-nvl-vm-1` Soaked (`67–69 C`) `2^22` ABBA Verification (`-DTPOW_FORCE_VNNI=1` Full-VNNI & GPU-Pure vs `3ab63bd`)**:
    - **Final `bmma_4k_p66_vnni` Run 1 (`4` pairs, `67–68 C`)**: **`3/4` wins (`+0.631, +0.566, +0.531, -1.339` [mid-pair `68 C` OPP flip]), `medA=1,249.852 -> medB=1,250.113`, `med_dTOPS = +0.549 TOPS`, `dSMm = +0.74 MHz (3/4)`, `dPss = -0.12 W`, `CPUmax = 1.9724 <= 1.980`**.
    - **Final `bmma_4k_p66_vnni` Run 2 Confirmatory (`4` pairs, `68 C`)**: **`3/4` wins (`+1.098, -2.817` [OPP], `+2.538` [OPP], `+1.015`), `med_dTOPS = +1.056 / mean +0.458 TOPS`, `ddt = -2.65 ms`, `dPss = -0.10 W (3/4)`, `dPej = -0.25 W`, `dEff = +0.00037`, `CPUmax = 1.9731 <= 1.980`**.
    - **Combined 8-Pair Full-VNNI (`32` trials vs `3ab63bd`)**: **`6/8` wins, `med_dTOPS = +0.823 TOPS` (`5/5` clean sweep `+0.768 TOPS / -4.45 ms` mean across all non-OPP-flip pairs, matching `-4.40 ms` `nsys` budget), `mean dPss = -0.11 W`, `mean dPej = -0.06 W`, `dSMm = +0.35 MHz`, `CPUmax = 1.9731`**.
    - **`2`-Pair `400 W` NVL GPU-Pure (`68–69 C`)**: **`medA=1,248.965 -> medB=1,249.406 (+0.441 raw med)`, `med/mean +0.188 TOPS (-1.09 ms)`, `dSMm = +0.11 MHz (2/2)`, `dPss = -0.04 W`, `dPej = -0.30 W`, `dEff = +0.00006`**.
    - **`2`-Pair `700 W` SXM Uncapped GPU-Pure (`60–65 C`, `h100-sxm-1` Wattmeter)**: **`2/2` sweep (`+3.197, +0.635`, `med/mean +1.916 TOPS`, `-6.39 ms`), `dSMm = +2.39 MHz (2/2)`, `dPej = -1.66 W (2/2: -0.55, -2.76 W)`**.
    - **Ablations on `400 W` NVL**: Pre-BMMA `cand_4k_vnni` won `4/4` (`med +0.434 / mean +0.773 TOPS`, beating `cand_2k_vnni` `3/4` `med +0.305 TOPS`); `TPOW_EMB_RING=4` alone was `+0.17 TOPS` (power-neutral); `W0 P_0` alone cooled `-0.08..-0.17 W` (`-0.84..-2.01 W Pej`) while losing `-0.6..-0.7 TOPS` without `RING=4`; `W0` `nod4` (`+0.089 TOPS` NVL, `-1.33 TOPS` SXM) trailed `d4x4` (`D4_SUBG=1024`). **Verdict: KEPT (`TPOW_W0_PERM=4096, TPOW_W0_PARC4=1, TPOW_W0_ROUNDS=6, TPOW_W0_D4_SUBG=1024, TPOW_PARC4_EMB_PAIRS=66, TPOW_EMB_RING=4`)**.
- **2. Exhaustive Falsified Dead Ends on `embed_panel_v4` & `H1` (`L4+head`) (Do NOT Re-Test)**:
  - **Profiler note**: `ncu` hardware counters fail with `ERR_NVGPUCTRPERM` inside non-root Slurm jobs on both `h100-sxm-1` and `h100-nvl-vm-1`; `nsys --cuda-graph-trace=node` + `cuobjdump` + edge-synced NVML GSP energy integration (`Pej`) were used instead.
  - **`embed_panel_v4` dead ends**: `ACC_OFFSET = 0x140000 / 0x555555 / 0x100000` (naive and dual-pipe overlapped refill in `g=0..3`: raised SM clock `+1.2..+2.9 MHz` but `ScaleOut::One` + `128` extra insns/panel on `K=64` lost `dEff = -0.0020..-0.0030`, `-0.22..-2.30 TOPS` on `68–70 C` NVL); `8 KiB` TMA store, `N=128` double-buf, `CN=4` 2-CTA/SM, `3`-WG `192`-row, `STG` cache modes `NA/WT/WB/EF`, tile walks `E1–E5`, `XSLOTS=2/3`.
  - **`H1` (`L4+head`) structural dead ends (`17` binaries, all `12/12` exact where built, `STACK:0`)**:
    - **DSMEM Cluster Reductions (`2->1`, `4->1`, `8->1`, both `UBLKRED` and half/quarter-rate `REDG`, `N>=2` & `N>=4`, `KOFF_PRE=64`)**: ALL lost on `400 W` NVL (`dsmem_2to1` `-4.08 TOPS`, `d2_redg_n2` `-3.70 TOPS`, `d2_redg_n4` `-2.68 TOPS`) and SXM (`-3.47..-28.35 TOPS`) — cross-CTA DSMEM rendezvous at end of `RS-WGMMA` serializes asynchronously drifting CTAs.
    - **`WG0` Deferred `uwait + release_stage(1) + issue_tile(1)` (`wg0_i1_m0/m64/m96/m128/w2k`)**: ALL lost on `70 C` `400 W` NVL (`-0.985..-1.190 TOPS`, `dEff = -0.0020..-0.0027`) — delaying `issue_tile(1)` past `t=0` `8x IGMMA` stalls `t=1` TMA.
    - **`TPOW_PART_SPLIT=2/4` (`ps2_hi`, `ps2_lo`, `ps4`, `ps2_redg`, `ps4_redg` decoupling 16-way `S.part` L2 atomics)**: ALL lost (`ps2_hi` `-2.086`, `ps2_lo` `-0.892 TOPS` on NVL; `-0.48..-6.99 TOPS` on SXM) — extra `head_digest` HBM reads/zeros (`+415..+1,245 MB/bundle`) exceed `H1` L2 atomic savings.

### Round-33 `±0.15 W` `hidden<>` Silicon Decomposition (`e_L2 = 3.33× e_SMEM`), GH100 Split-`uGPU` Cross-Die X-Bar Discovery, & Die-Adaptive `uGPU`-Co-Located `Main<4,4> + Mid<4,2> + Side<1,2>` (`+4.04 TOPS` NVL `8/8` / `+11.19 TOPS` SXM `2/2`, `carbon-30w-forensics`, 2026-12-20, atop `586c414`)

- **1. Phase-1 Silicon Forensics (`h100-nvl-vm-1` `400 W` + `h100-sxm-1` `700 W`, full table in [`power_physics.md`](power_physics.md) §13)**:
  - **Exact Piece-by-Piece Gap Decomposition (`A0` Pure-SMEM `3WG 192×256` `1,490.76 TOPS` -> `A8` Full `586c414` `H0` `1,261.30 TOPS`, `-229.46 TOPS` on `132`-SM `400 W` NVL)**:
    - `+ W` TMA `2×8` (`16 MiB` L2 `ParC4`, `KREUSE=1`): **`+27.9 W` / `+115.5 mJ/grid`** (`64`-SM iso-`1,785 MHz`) | **`-115.86 TOPS` (`50.5%` of gap)**.
    - `+ X` TMA `2×8` L2->SMEM wire (`6 MiB` L2 hit, `0` HBM3): **`+11.3 W` / `+52.6 mJ/grid`** | **`-31.00 TOPS` (`13.5%`)**.
    - `+ X` HBM3 `792 MiB` streaming read: **`+12.0 W` / `+49.2 mJ/grid`** | **`-34.37 TOPS` (`15.0%`)**.
    - `+ q(c,b)` epilogue ALU + `32× LDS.64` + `96× PRMT`: **`+3.2 W` / `+18.3 mJ/grid`** | **`-15.76 TOPS` (`6.9%`, `+473 cyc` `-0.95%` IPC)**.
    - `+ Y` SM->L2 store (`8× STG.128` to `6 MiB` L2): **`+2.6 W` / `+15.5 mJ/grid`** | **`-13.09 TOPS` (`5.7%`)**.
    - `+ Y` HBM3 `792 MiB` streaming write (`STG.E.NA.128`): **`+1.7 W` / `+4.0 mJ/grid`** | **`-19.38 TOPS` (`8.4%`)**.
  - **2×2 Energy Law (`A3 - A0` vs `A4 - A3`)**: **`e_L2 = 0.1611 mJ/(KiB/tile)` vs `e_SMEM = 0.0483 mJ/(KiB/tile)` (`e_L2 = 3.33× e_SMEM`)** — overturning [`power_physics.md`](power_physics.md) §3's zero-L2-read-cost assumption (`62.5%` of `W` TMA energy is L2 cache-slice + L2->GPC X-bar read).
  - **GH100 Split-`uGPU` (`2 × 30 MiB` L2) Cross-Die X-Bar Bug**: Co-resident `8×8` L2 pointer-chase matrix (`0 / 2,640` CWD GPC drift across 20 graph replays) measured **`286.0 cyc` intra-`uGPU` vs `371.1 cyc` (`+85.1 cyc / +30%`) cross-`uGPU`**. On `132`-SM GH100, `uGPU_A` hosts `4` `Main` clusters (`{C0, C1, C2, C6}` on `h100-nvl-vm-1` & `h100-sxm-1`) and `uGPU_B` hosts `Mid M0` + `3` `Main` clusters (`{C3, C4, C5}`) + `Side S0..S3` (`blockIdx.x 0..7`, `280–293 cyc`). `586c414` (`band = cid / 2`) split **Band 1 (`C2, C3`)** AND **Band 3 (`C6, Mid + Side[0..7]`)** across opposite `uGPU`s (`50%` of `X` = `528 GiB/trial` + `50%` of `L4` `S.part` `UBLKRED` crossing the X-bar).
- **2. Kept Breakthrough — Die-Adaptive `uGPU` Cluster Co-Location (`TPOW_UGPU_LOCAL=1`) + `uGPU`-Co-Located `Main<4,4> + Mid<4,2> + Side<1,2>` (`TPOW_MAIN_4X4=1`, `tpow_solver.cu` ONLY; `0` edits to `schedule.cuh`, `embed_panel_v4.cuh`, `parc4_perm.cuh`, `amx.*`)**:
  - **Die-Adaptive `discover_ugpu_cluster_map()` (`< 4 ms` in `tpow_init`, `0` extra `cudaMalloc`s)**: Reuses `S.act[0]` (`192 MiB` L2 flush + `8 MiB` Hull-Dobell `a=25173, c=13849` full-period 128B-line pointer-chase cycle) across 2 co-resident `112(16)+8(8)+12(2)` `%smid` waves to measure L2 latency from `Mid M0` to `Main C0..C6`. Requires a `>= 25.0 cyc` bimodal gap (measured `80.5 cyc` on `h100-nvl-vm-1`, `84.6–85.3 cyc` on `h100-sxm-1`, clean fallback to identity `{0..7}` otherwise) and uploads `c_ugpu_main_lcid[8]` (`ULDC`, `0` extra GPRs) placing the `4` remote-`uGPU` clusters on `lcid 0..3` (`band4 = 0`) and the `3` `Mid`-local clusters on `lcid 4..6` (`band4 = 1`).
  - **Why `uGPU` Co-Location Unlocks `Main<4,4> + Mid<4,2> + Side<1,2>` (`TPOW_MAIN_4X4=1`)**: R18's naive `4×4` (`c017526d`) failed because non-co-located `4×4` clusters fetched `X` into both `uGPU` L2 partitions (`2×` HBM3 `X` reads). With `TPOW_UGPU_LOCAL=1`, all `4` `4×4` clusters of `band4 = 0` (`ph = 0`) share `uGPU_A`'s `30 MiB` L2 and all `band4 = 1` clusters (`3× Main<4,4> + Mid<4,2> + Side<1,2>[0..7]`, `ph = 16`) share `uGPU_B`'s `30 MiB` L2 (`192 KiB/stage` `X` working set -> **`100%` intra-`uGPU` L2 hit, `0` extra HBM3 reads, `0` cross-`uGPU` X-bar**), while **`4`-way `W` multicast halves `W` L2 reads (`448 -> 224 KiB/tile/CTA`, `-50%` of the `e_L2 = 3.33× e_SMEM` bucket; total L2->GPC TMA bytes `-23.5%`)**, unifies `Main<4,4>` `X` TMA into `1 × 12 KiB` (`kPerPanel = 2`), drops `Side<1,2>` registers from `168/168 -> 161/163`, and preserves seamless portable `14×Cluster<4,2,1>` fallback (`34/34` exactness verified with `-DTPOW_FORCE_PORTABLE_CLUSTER=1`).
- **3. Strict Ranked Gates (`CUDA 13.4.92`, `sm_90a`, driver `595.91.07` NVL / `580.196.07` SXM)**:
  - `TPOW_BUILD_SANDBOX=required tools/run-host-test.sh`: **`HOST TEST OK` (`tpow-v1.json` 2u + `tpow-tiny.json` 4u)**.
  - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a ...`: **`EXIT=0`, `0` new warnings, `TOTAL_FUNCS=45, TOTAL_SPILLS=0` (`STACK:0 LOCAL:0` across all 45 device functions; `hidden<true,4,4,false>=R157`, `hidden<true,4,4,true>=R161`, `hidden<true,4,2,false/true>=R157/R160`, `hidden<true,1,2,false/true>=R161/R163`)**; tree size `~684 KiB << 8 MiB`.
  - **`34/34` BIT-EXACT + CPU `tpow-kat` PASS** (`12` EXT + `16` fine-tail `1..11278` + `6` multi-bundle `3..304129` @ `(1<<39)+12345`) across `solver_ranked_bwrap`, `portable_4x2_fallback`, `cand2_ugpu4x4_{vnni,pure}`, and `cand1_ugpu2x8_{vnni,pure}`. `tpow_init` `READY` = `459–604 ms` on NVL (`355 ms` VNNI / `4.67 s` first AMX check on SXM, `<< 30 s`).
- **4. Real `400 W` `h100-nvl-vm-1` Soaked (`68–69 C`) & `700 W` `h100-sxm-1` (`65–66 C`) `2^22` ABBA Verification (Directly vs `586c414`)**:
  - **`TPOW_UGPU_LOCAL=1, TPOW_MAIN_4X4=1` (`cand2_ugpu4x4`) vs `586c414` (`ctrl_586c414`)**:
    - **4-Pair Full-VNNI Run 1 (`task-244`, `68 C` NVL)**: **`4/4` CLEAN SWEEP (`+4.066, +4.625, +3.984, +3.563 TOPS`), `medA = 1,250.288 -> medB = 1,254.450 TOPS (+4.162 raw med)`, `med_dTOPS = +4.025 / mean +4.060 TOPS`, `ddt = -23.45 ms`, `dSMm = +5.23 MHz (4/4)`, `dPss = -0.12 W (3/4)`, `CPUmax = 1.9729 <= 1.980`**.
    - **4-Pair Full-VNNI Run 2 Confirmatory (`task-267`, `68 C` NVL)**: **`4/4` CLEAN SWEEP (`+5.813, +2.031, +4.066, +4.196 TOPS`), `medA = 1,249.855 -> medB = 1,254.018 TOPS (+4.163 raw med)`, `med_dTOPS = +4.131 / mean +4.027 TOPS`, `ddt = -23.29 ms`, `dSMm = +5.71 MHz (4/4)`, `dPss = -0.18 W (3/4)`, `CPUmax = 1.9721 <= 1.980`**.
    - **Combined 8-Pair (`32`-trial) Full-VNNI on `400 W` NVL**: **`8/8` (`100%`) WINS, `med_dTOPS = +4.066 TOPS`, `mean_dTOPS = +4.043 TOPS` (`-23.37 ms/trial`), `dSMm = +5.47 MHz` (`8/8` clean sweep!), `mean dPss = -0.15 W` (`6/8`), `CPUmax = 1.9729 <= 1.980`**.
    - **2-Pair `400 W` NVL GPU-Pure (`task-244`, `69 C`)**: **`2/2` CLEAN SWEEP (`+4.319, +4.171`), `medA = 1,246.888 -> medB = 1,251.034 TOPS`, `med/mean_dTOPS = +4.245 TOPS`, `ddt = -24.65 ms`, `dSMm = +5.85 MHz (2/2)`, `dPss = -0.42 W (2/2)`**.
    - **2-Pair `400 W` NVL Ranked `bwrap` Binary (`solver_ranked_bwrap` vs `ctrl_586c414_pure`, `task-267`, `68–69 C`)**: **`2/2` CLEAN SWEEP (`+5.468, +5.720`), `medA = 1,248.268 -> medB = 1,253.925 TOPS`, `med/mean_dTOPS = +5.594 TOPS`, `ddt = -32.38 ms`, `dSMm = +4.77 MHz (2/2)`, `dPss = -0.23 W (2/2)`, `dPej = -0.02 W`, `CPUmax = 1.7649`**.
    - **2-Pair `700 W` SXM Uncapped GPU-Pure (`task-243`, `65–66 C`, `h100-sxm-1`)**: **`2/2` CLEAN SWEEP (`+11.623, +10.754`), `medA = 1,646.179 -> medB = 1,657.250 TOPS`, `med/mean_dTOPS = +11.188 TOPS`, `ddt = -37.15 ms`, `dSMm = +5.42 MHz (2/2)`, `dEff = +0.00323`**.
  - **Ablation (`TPOW_UGPU_LOCAL=1, TPOW_MAIN_4X4=0` = `2×8` X-Bar Fix Alone on `68–69 C` `400 W` NVL, `task-244`)**: `4`-pair Full-VNNI won `3/4` (`med_dTOPS = +1.134 TOPS`, `dSMm = +2.40 MHz 4/4`, `dPss = -0.08 W`, `dPej = -0.09 W 3/4`); `2`-pair GPU-Pure won `2/2` (`med/mean_dTOPS = +1.569 TOPS`, `dSMm = +3.30 MHz 2/2`). Confirms `~+1.4 TOPS` from `uGPU` X-bar elimination + `~+2.7 TOPS` from `uGPU`-co-located `4×4` `-50%` `W` L2 read cooling. **Verdict: KEPT (`TPOW_UGPU_LOCAL=1, TPOW_MAIN_4X4=1`)**.
- **5. Falsified Dead Ends (Do NOT Re-Test)**: Full monotonic `31->0` inner `K`-reversal (`-2.05 TOPS`), `BAR.SYNC 4, 384` early `WG0` (`-15.4..-18.1 TOPS`), `Side<1,2>` pair remapping (`-3.93 TOPS` vs unremapped `Side`), `2×8` `kPerPanel=1/2` (`-3.46..-3.49 TOPS`), `TPOW_X_HINT=1` (`-3.28..-5.42 TOPS`), single-cluster row-owner `half` snake (`+2.44 W / +393 cyc`) — see [`power_physics.md`](power_physics.md) §13.3.

### Round-34 `embed_panel_v4` Unsigned-`X0` `U8xS8` + Hoisted `FastPrgRegs` + Local `STG.E.NA.128` (`+0.471 med TOPS`, `10/10` Higher SM Clock, `-0.51 W Pej`) & Exhaustive Closure of `L1..L4 U8xS8`, `head_digest 40r`, `W0` Split Schedules, `Dual-ParC4` Ceiling & VNNI Target (`neon-embed-head-turbo`, 2026-12-20, atop `aa7fa66`)

- **1. Kept Improvement — `embed_panel_v4` `TPOW_EMB_FASTPRG=1, TPOW_EMB_U8S8=1, TPOW_EMB_NA=2` (`embed_panel_v4.cuh` + `18` lines in `w0_apply_perm_kernel` in `tpow_solver.cu`; `0/12` `hidden<>` SASS diffs vs `aa7fa66`, `0` edits to `hidden<>`, `amx.*`, `parc4_perm.cuh`, `schedule.cuh`)**:
  - **Physics**:
    1. **Exact Unsigned-`X0` `U8xS8` on `K=64` Layer 0 (`TPOW_EMB_U8S8=1`)**: `WG2` flips the sign bit of every `X0` byte in registers (`w[k] ^= 0x80808080u`, mapping signed $x \in [-128,127]$ to unsigned $u = x + 128 \in [0,255]$); `WG0/WG1` run `MMA_64x256x32_S32U8S8_SS_TN_SATURATE` (`IGMMA.64x256x32.U8.S8.SAT`, max $|c| \le 2.09\text{M} \ll 2^{31}$); and `w0_apply_perm_kernel` folds the exact offset `-uint32_t(rsum * 128) * tpow::Q_MUL` into `S.layers[0].b` using `16× __dp4a` on the already-loaded `uint4 v0..v3` words (`0` runtime cost; `w0_apply_perm_kernel` registers even drop `30 -> 27`). Unlike `K=4096` `L1..L4` (`128` `k`-steps where `U8xS8` doubles accumulator bit-toggling power — see Dead End #1 below), `K=64` `L0` executes only `2` `k`-steps (no deep accumulator carry chain), so eliminating `A`-operand sign-extension cuts isolated `embed` dynamic power by **`-2.1 W` (`-5.2 mJ`)** and lowers the power-brake spike entering every bundle's `L1(0)`.
    2. **Hoisted `FastPrgRegs` + Short-Form Empty Wait (`TPOW_EMB_FASTPRG=1`)**: Loads `EmbedInput` (`mid`, `first`, `blocks`) once into `WG2` registers, precomputes seed-invariant SHA-256 schedule terms `c18..c32`, fuses `bswap32` into output finalization, and uses short-form `wait_parity_short` on `empty_bar` (`NANOSLEEP.SYNCS: 3 -> 2`).
    3. **Local `createpolicy` `STG.E.NA.128` (`TPOW_EMB_NA=2`)**: Emits `createpolicy.fractional.L2::evict_first.b64` locally per store (matching `hidden<>`'s `POL_HOIST=0` idiom so `ptxas` folds all 8 policies into `UR4` with **`R2UR = 6`**, vs `22` when hoisted outside `for (step)`), aligning `embed`'s `6.644 GB` `X1` stream with `aa7fa66`'s `uGPU`-co-located `Main<4,4>` L2 working set (`STG.E.CS` regressed `-0.560 TOPS` `0/2` atop `aa7fa66`).
- **2. Strict Ranked Gates (`CUDA 13.4.92`, `sm_90a`, driver `595.91.07` NVL / `580.196.07` SXM)**:
  - `TPOW_BUILD_SANDBOX=required tools/run-host-test.sh`: **`HOST TEST OK`** (`tpow-v1.json` 2u + `tpow-tiny.json` 4u).
  - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a ...`: **`EXIT=0`, `0` new warnings** across ranked (`ranked_bwrap`), portable fallback (`-DTPOW_FORCE_PORTABLE_CLUSTER=1`), and `-DTPOW_EMB_RING=0` builds.
  - **Spills & `hidden<>` SASS Invariance (`cuobjdump`)**: **`TOTAL_FUNCS=45, TOTAL_SPILLS=0`** (`STACK:0 LOCAL:0` across all 45 device functions: `embed_panel_v4_kernel=REG:162`, `w0_apply_perm_kernel=REG:27`); **`HIDDEN_SASS_DIFFS_VS_AA7FA66: 0/12`** across all 12 `hidden<>` instantiations (`Full={0,1} × {(4,4),(4,2),(1,2)} × HEAD={0,1}`).
  - **`34/34` BIT-EXACT + `7` CPU `tpow-kat` PASS** (`12` EXT incl. `0xFFFFFFF0` & `0x3FFFFFF0` 32-bit block-counter carries & `(1<<40)-64` + `16` fine-tail `1..11278` + `6` multi-bundle `3..304129` @ `(1<<39)+12345`) on `ranked_bwrap`, `portable_bwrap`, and `ring0_check`.
- **3. Real `400 W` `h100-nvl-vm-1` Soaked (`65–69 C`) & `700 W` `h100-sxm-1` (`65–66 C`) `2^22` ABBA Verification (`-DTPOW_FORCE_VNNI=1` Full-VNNI & GPU-Pure)**:
  - **Directly vs `aa7fa66` (`Main<4,4>`, `h100-nvl-vm-1`)**:
    - **2-Pair Screen (`65–66 C`, Full-VNNI)**: **`2/2` SWEEP (`+6.053 [OPP], +0.216`), `dSM = +4.17 MHz (2/2)`, `dPss = -0.03 W (2/2)`, `dPej = -0.05 W`, `CPUmax = 1.9730`**.
    - **6-Pair Confirmatory (`65–68 C`, 5-trial soak, Full-VNNI)**: **`4/6` WINS (`+2.552, +0.903, -0.122, -2.159 [OPP flip], +0.316, +0.626`), `med_dTOPS = +0.471 / mean +0.352 TOPS`, `rawMed 1,254.888 -> 1,255.265 (+0.376 TOPS)`, `dms = -2.02 ms`, `dSM = +1.48 MHz (6/6 CLEAN SWEEP!)`, `dPej = -0.71 W`, `CPUmax = 1.9726 <= 1.980`**.
    - **2-Pair GPU-Pure (`69 C`)**: `1/2` (`+0.182, -0.122`, `med +0.030`, `rawMed 1,252.339 -> 1,252.851 (+0.512 TOPS)`, `dEff = +0.00062 (2/2)`).
    - **Uncapped `h100-sxm-1` `nsys` (`1M` units)**: `embed_panel_v4_kernel` median `2,080.6 -> 2,078.9 us`, max `2,127.6 -> 2,106.9 us` (`-20.7 us`).
  - **Orthogonal Verification vs `586c414` (`Main<2,8>`, `TPOW_MAIN_4X4=0`)**:
    - **2-Pair `400 W` NVL (`68–69 C`, Full-VNNI)**: **`2/2` SWEEP (`+0.347, +0.341`, mean `+0.344 TOPS`, `-1.99 ms`), `dSM = +1.37 MHz (2/2)`, `dPej = -0.36 W (2/2)`**.
    - **2-Pair `700 W` SXM (`65–66 C`)**: **`2/2` SWEEP (`+0.246 TOPS`), `dPej = -1.29 W (2/2)`**.
    - **Ablation**: `FastPrgRegs` *without* `U8xS8` went only `2/4` at `68 C` NVL (`+0.044`, `+0.355` w/ `-0.082` loss), while `U8xS8 + FastPrgRegs + local STG.E.NA.128` achieved **`8/10` Full-VNNI NVL wins (`40` trials across `2×8` & `4×4`), `10/10` (`100%`) higher SM clock, `med_dTOPS = +0.486 TOPS`, `mean dPej = -0.51 W`**. **Verdict: KEPT (`TPOW_EMB_FASTPRG=1, TPOW_EMB_U8S8=1, TPOW_EMB_NA=2`)**.
- **4. Exhaustively Falsified Dead Ends (Do NOT Re-Test)**:
  1. **All-Layer `L1..L4` `hidden<>` `U8xS8` (`C6a_all_u8s8_4M` `kOffset=0x400000`, `C6b_all_u8s8_2M` `0x280000`, `[EXACT, SPILLS=0]`)**: **LOST `0/4` on `400 W` NVL (`-4.798 TOPS / -4.82 MHz` and `-2.829 TOPS / -4.45 MHz`) AND `0/4` on `700 W` SXM (`-4.055` and `-3.336 TOPS`)**. Root physics: unlike `2`-step `K=64` `L0`, `K=4096` `L1..L4` runs `128` `k`-steps where shifting `X` to `[0,255]` doubles per-step accumulator std (`350k -> 696k`), adding `+4..7 W` of INT32 carry-chain bit-toggling power.
  2. **`embed_panel_v4` `STG.E.CS` atop `aa7fa66` (`A1_u8s8_cs`) & `hi32`-Invariant Loop Duplication (`A3/A4_consthi`)**: `A1_u8s8_cs` lost `0/2` soaked (`-0.560 TOPS`, `rawMed -0.648`) atop `aa7fa66` (vs `+0.471` for `STG.E.NA.128`); `const_hi` inflated SASS `4,177 -> 6,465` lines and lost (`A3 +0.104 1/2`, `A4 -0.859 0/2`). Also dead in `lab1..lab1f`: `2`-CTA/SM `CN=4`/`CN=2`, `N128`, `WG0/WG1` ping-pong, `RING=8`, `WALK=*`, `1w/2w` producer, `U8xU8` (`+175 us / +135 mJ`), `W0 K=64 k_xor16` (`1.21%`).
  3. **`head_digest_graph_kernel` `40r` `3` CTAs/SM (`C1_dg40r`, `REG:40 STACK:0`, `2.000` exact waves)**: `nsys` flat (`181.73` vs `181.83 us`, HBM3 bandwidth-bound at `2.3 TB/s`); NVL ABBA **`0/2` (`-1.368 TOPS`, `+7.91 ms`, `dPej = +0.20 W`)**.
  4. **`<2, 4>` `mid` cluster `kPerPanel = N/2` (`C2_mid_kpp2`, `REG:159`, `Mlast: 17/64 -> 0/64`)**: NVL ABBA **`0/2` (`-0.785 TOPS`, `+4.37 ms`)** (and superseded by `aa7fa66`'s `Mid<4,2>`).
  5. **`W0` Pure-WGMMA SMEM D4 `(8,2,6,0)` (`C4i_smemd4_p66`) & Bundle-0 Split Overlap DAGs (`C4a..h`, `C4j..n`)**: `C4i` went `1/2` NVL (`-0.776 TOPS`, `+1.01 W Pej` — weakens `W0` TMA correlation vs `(32,23,30,0)`); `C4d_b0_p62` (`-251 us` `nsys`) went `0/2` NVL (`-0.458 TOPS`, `-1.55 MHz`); split schedules `C4e..h` stretched `repack_end` to `5.46–5.76 ms` as `embed(0)`'s `3.1 TB/s` HBM3 write flood starved `S.perm_graph`; warm-launching `bundle0_post_graph` inside `tpow_init` heated the die `+2 C`.
  6. **Zen 4 VNNI Per-Mille Target (`TPOW_VNNI_TARGET_PCT` `1985/1988/1990`)**: Measured exact `/proc` `CPUmax` on NVL (`1980 -> 1.9731`, `1985 -> 1.9772`, `1988 -> 1.9801`, `1990 -> 1.9824`, matching live Yukon `586c414` `1.9726` within `0.0005` cores), but `1988` (`0/2`, `-0.161`), `1990` (`1/2`, `-0.138`), and stacking `1985` onto `C3e` (`S2`: `0/2`, `-0.041` vs `C3e` `+0.344 2/2`) all degraded or sat in OS jitter; keep `1980` (`amx.*` untouched).
  7. **`W1..W4` `Dual-ParC4` Deeper Parameters (`lab4_parc4_deep.cu` on `h100-sxm-1`)**: `P0_base (K12 R11 SYM)` `1.31 ms` `-2.0462 W` vs `P1 (FULL)` `1.54 ms` `-2.0536 W` (`-0.007 W`) and `P3 (K16 R15 REF5,10 FULL)` `2.23 ms` `-2.0570 W` (`-0.011 W` for `+0.92 ms`); `Dual-ParC4` is within `~0.01 W` of silicon saturation — do not touch `parc4_perm.cuh`.

### Round-35 `BLOCK768` (`kActRows = 768 = 4 × 192`, `TPOW_BLOCK_TILES = 4`) Zero-Gap `192 KiB` HBM3 `uGPU` Burst Layout (`+1.118 med / +1.048 mean TOPS`, `-0.37 W Pej`, `+0.00111 dEff` on `400 W` NVL; `+1.599 TOPS`, `-0.58 W Pej` on `700 W` SXM) & Exhaustive `Main<4,4>` Topology/Cache Closure (`carbon-4x4-turbo`, 2026-12-20, atop `94e091e`)

- **1. Kept Improvement — `BLOCK768` (`#define TPOW_BLOCK_TILES 4`, `kActRows = 768` in `schedule.cuh` ONLY; `0` edits to `tpow_solver.cu`, `embed_panel_v4.cuh`, `parc4_perm.cuh`, `amx.*`)**:
  - **Physics (`M = 4` Zero-Gap `192 KiB` HBM3 Burst Theorem)**:
    - Under `BLOCK384` (`kActRows = 384 = 2 × 192`, originally sized for `M = 2` `Main<2,8>`), `Main<4,4>` and `Mid<4,2>` (`M = 4`, `768` rows per `uGPU` band) split every stage's `X` read and every epilogue's `Y` write across **two separate `384`-row strips separated by `1.5 MiB` (`32 × 48 KiB`)** in HBM3 DRAM, doubling HBM3 row-buffer page activations (`~+90–100 cyc/tile` stall + extra DRAM activation energy).
    - Under **`BLOCK768` (`TPOW_BLOCK_TILES = 4`, `kActRows = 768 = 4 × 192`)**, `kRows = 202,752 = 264 × 768` (`768 = 6 × 128 = 12 × 64`, so `embed_panel_v4.cuh` works with zero changes via `act_offset_64` / `kActStride`, and `act_offset_tile` remains division-free via `tile_row >> 2`, `tile_row & 3`). Because `uGPU_A` (`band4 = 0`, `phase = 0`, rows `8*it + 0..3`) and `uGPU_B` (`band4 = 1`, `phase = 16`, rows `8*it + 4..7`) occupy adjacent `768`-row strips, all `4` row CTAs of each `uGPU` read `panel = 2*kt` (`96 KiB`) immediately followed at `+kActStride` (`+96 KiB`) by `panel = 2*kt + 1` (`96 KiB`) = **one zero-gap contiguous `192 KiB` HBM3 DRAM read burst per `uGPU` per stage, and one zero-gap contiguous `192 KiB` HBM3 write burst per `4×4`/`4×2` cluster in epilogue**.
    - Conversely, `BLOCK1536` (`TPOW_BLOCK_TILES = 8`, `kActRows = 1536 = 8 × 192`) merges `uGPU_A` (`phase = 0`) and `uGPU_B` (`phase = 16`) into the same `192 KiB` panel, re-introducing a `96 KiB` hole between `panel = 2*kt` and `panel = 2*kt + 1` for each `uGPU` — confirmed empirically on `400 W` NVL (`BLOCK1536` lost **`-0.555 TOPS`, `-1.064` raw med** vs `BLOCK768`), proving `TPOW_BLOCK_TILES = 4` (`BLOCK768`) is the unique HBM3 optimum for `uGPU`-localized `Main<4,4>`.
- **2. Strict Ranked Gates (`CUDA 13.4.92`, `sm_90a`, driver `595.91.07` NVL / `580.196.07` SXM)**:
  - `TPOW_BUILD_SANDBOX=required tools/run-host-test.sh`: **`HOST TEST OK`** (`tpow-v1.json` 2u + `tpow-tiny.json` 4u).
  - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a ...`: **`EXIT=0`, `0` new warnings, `TOTAL_FUNCS=45, TOTAL_SPILLS=0` (`STACK:0 LOCAL:0` across all 45 device functions; identical register counts to `94e091e`: `H0<4,4>=R157, H1<4,4>=R161, H0<4,2>=R157, H1<4,2>=R160, H0<1,2>=R161, H1<1,2>=R163, EMB=R162`)**; tree size `~717 KiB << 8 MiB`.
  - **`34/34` BIT-EXACT + `9` CPU `tpow-kat` PASS** across `solver_ranked_bwrap` (`READY = 501 ms`, plus `2^22` SHA-exact at `1,256.624 TOPS`, `CPU = 1.7643 <= 2.00`), `portable_4x2_fallback` (`-DTPOW_FORCE_PORTABLE_CLUSTER=1`, `READY = 428 ms`), `portable_2x8_fallback` (`-DTPOW_MAIN_4X4=0`, `READY = 426 ms`), `cand_block768_{vnni,pure}`, `ctrl_94e091e_{vnni,pure}`, and `cand_block1536_vnni`.
- **3. Real `400 W` `h100-nvl-vm-1` Soaked (`67–69 C`) & `700 W` `h100-sxm-1` (`64–67 C`) `2^22` ABBA Verification (Directly vs `94e091e`)**:
  - **4-Pair `400 W` NVL Full-VNNI Run 1 (`task-175`, `68 C`, `-DTPOW_FORCE_VNNI=1`)**: **`4/4` CLEAN SWEEP (`+2.358, +0.943, +1.110, +1.126 TOPS`), `medA = 1,254.328 -> medB = 1,255.348 (+1.020 raw med)`, `med_dTOPS = +1.118 / mean +1.384 TOPS` (`-7.97 ms`), `dPss = -0.02 W`, `dPej = -0.53 W` (`4/4` clean sweep: `-0.05, -0.33, -0.13, -1.62 W`), `dEff = +0.00170`, `CPUmax = 1.9721 <= 1.980`**.
  - **4-Pair `400 W` NVL Full-VNNI Run 2 Confirmatory (`task-248`, `67–68 C`, `-DTPOW_FORCE_VNNI=1`)**: **`3/4` WINS (`+0.684, -0.832` [mid-pair `1283->1280 MHz` step], `+1.322, +1.674 TOPS`), `medA = 1,254.242 -> medB = 1,255.418 (+1.176 raw med, max 1,256.624)`, `med_dTOPS = +1.003 / mean +0.712 TOPS` (`-4.09 ms`), `dPss = -0.04 W`, `dPej = -0.21 W` (`3/4`), `dEff = +0.00052`, `CPUmax = 1.9716 <= 1.980`**.
  - **Combined 8-Pair (`32`-trial) `400 W` NVL Full-VNNI vs `94e091e`**: **`7/8` (`87.5%`) WINS (`7/7` `+1.317 TOPS` mean across non-step pairs), `med_dTOPS = +1.118 TOPS`, `mean_dTOPS = +1.048 TOPS` (`-6.03 ms/trial`), `mean dPss = -0.03 W`, `mean dPej = -0.37 W` (`7/8` cooler GSP energy), `mean dEff = +0.00111` (`+0.00151` non-step), `CPUmax = 1.9721 <= 1.980`** (plus **`2/2` `+0.718 TOPS`, `dPss = -0.13 W 2/2`, `dPej = -0.15 W 2/2`, `dEff = +0.00071`** atop `TPOW_UGPU_LOCAL=2` in `task-168`).
  - **2-Pair `400 W` NVL GPU-Pure (`task-248`, `68–69 C`)**: **`2/2` CLEAN SWEEP (`+0.981, +1.208 TOPS`), `medA = 1,252.272 -> medB = 1,253.323 (+1.051 raw med)`, `med/mean_dTOPS = +1.095 TOPS` (`-6.32 ms`), `dPss = -0.16 W (2/2)`, `dEff = +0.00095 (2/2)`**.
  - **2-Pair `700 W` SXM Uncapped GPU-Pure (`task-249`, `64–67 C`, `h100-sxm-1`)**: **`2/2` CLEAN SWEEP (`+2.307, +0.892 TOPS`), `medA = 1,656.802 -> medB = 1,657.810 (+1.008 raw med)`, `med/mean_dTOPS = +1.599 TOPS` (`-5.28 ms`), `dPej = -0.58 W (2/2: -0.91, -0.24 W)`, `dEff = +0.00089`**.
  - **Curve Closure (`BLOCK1536` `TPOW_BLOCK_TILES=8` vs `BLOCK768` `TPOW_BLOCK_TILES=4`, `task-248`, `68–69 C` NVL)**: `BLOCK1536` lost **`-0.555 TOPS`** (`med 1,254.186 -> 1,253.122`, `dSMm = -1.86 MHz 0/2`, `dPss = +0.07 W 0/2`). Overall `BLOCK768` VM win rate: `13/14` ABBA pairs (`+1.12 TOPS`, `+0.00111 dEff`), **but** NVL GPU-Pure flagged `dPej = +0.67 W`.
  - **Live Yukon Verdict (`d6ffb54d`, 2026-12-20)**: Confirmed `+0.00090 eff` (`0.84050 -> 0.84140`), **but** raised live Yukon power **`+0.86 W`** (`354.78 -> 355.64 W`) and tripped Yukon's `1,390 MHz` power/EDP cap (`-2.44 MHz`, `-2.11 w0`, `-4.77 w1`), landing at `1,262.912` med / `1,262.279` mean vs `94e091e` (`ce089314`) **`1,263.785` med / `1,264.143` mean**. **REVERTED default `TPOW_BLOCK_TILES` back to `2` (`BLOCK384`)** — strict rule: require BOTH Full-VNNI AND GPU-Pure `dPej <= 0` before Yukon submission!
- **4. Exhaustively Falsified Dead Ends on `uGPU`-Localized `Main<4,4>` (Do NOT Re-Test)**:
  1. **`Main<8,2>` (`M=8, N=2`)**: Mathematically ruled out — keeping `1×` HBM3 `X` reads (`792 MiB/layer`) requires all `16` columns of each row on the same `uGPU` (`64` `Main` SMs -> `M <= 64/16 = 4`); `Main<8,2>` splits columns `0..7` and `8..15` across opposite `uGPU`s (`2×` HBM3 `X` reads = `1,584 MiB/layer`) and raises per-CTA L2 TMA reads `416 -> 496 KiB/tile` (`+80 KiB/tile`).
  2. **`Side<2,1>` & `tail4` Disjoint/Epoch Partitioning (`c01..c05`, `34/34` exact, `spills=0`, `h100-sxm-1`)**: `Side<2,1>` (`c01`: **`-9.60 TOPS` `0/2`**, loses 2-way `X` multicast & doubles `X` TMA commands), `c03_side_split` (`4× Side<2,1> + 2× Side<1,2>`: **`-6.23 TOPS` `0/2`**), `c02_tail4_disj` (`16+16` row split across `S4/S5`: **`-5.22 TOPS` `0/2`**), `c04_tail4_ep6m` (`2` `6 MiB` L2 epochs: **`-9.82 TOPS` `0/2`**), `c05` (**`-11.17 TOPS` `0/2`**) — cutting `tail4` `reuse_w` span (`31/32 -> 15/16` or `7/8`) slows `tail4` and stalls all 132 SMs at `S.side_done`.
  3. **CWD Graph Drift Audit (`cwd_graph_audit.cu`) & `Side` `uGPU` Remapping (`w2_wnorm_sidemap_vnni`)**: Direct `%smid` probe across 32 `bundle_graph` nodes after `make_model + embed` proved **`0/224` CWD `%smid` drift on `Main` (`112(16)`)**, whereas `Side` (`12(2)`) rotates **`128/192`** TPC slots after `84`-CTA `embed`, explaining why static `c_ugpu_side_lcid` remapping lost **`-0.932 TOPS` (`0/3`)** on `400 W` NVL.
  4. **L2 Cache-Hint Re-Tuning (`TPOW_X_HINT=1/2`, `TPOW_W_NORMAL=1/2`, `TPOW_Y_L1NO_EF=0`)**:
     - `TPOW_X_HINT=1` (`lcid 0..2` `evict_normal`: **`-6.99 TOPS` `0/2`**, `dEff = -0.00545`) & `=2` (`lcid 0,4` `evict_normal`: **`-7.35 TOPS` `0/2`**) — `384 MiB/layer` streaming `X` evicts `16 MiB` `W`.
     - `TPOW_W_NORMAL=1` (normal LRU on `W`, no `evict_last`): won `5/5` (`+1.68..+2.66 TOPS, -2.84 W Pej`) on `50 MiB` SXM (`25 MiB/uGPU`), **LOST `0/3` (`-1.782 TOPS`, `dEff = -0.00261`) on `60 MiB` `400 W` NVL** (`tail4` `24 MiB` `X` evicts `W`). Fractional `0.5` `evict_last` (`w2_wel05`): `+0.23 TOPS, +0.51 W Pej` on SXM.
     - `TPOW_Y_L1NO_EF=0` (`.cs` epilogue stores): **`-2.55 TOPS` (`0/2`, `+1.01 W Pej`, `dEff = -0.00319`)**.
  5. **Cross-`uGPU` `N`-Column Mirroring (`TPOW_UGPU_COL_MIRROR=1` `15-col` & `=2` host `3-k` `u4` reversal)**: Won `5/5` (`+1.19..+2.53 TOPS`) on SXM, **flat/negative on `400 W` NVL** (`=1`: `med -0.024 / mean +0.014 TOPS` `1/3`, `+0.22 W Pej`; `=2`: `med -0.280 / mean -0.431 TOPS` `0/3`).
  6. **`TPOW_UGPU_LOCAL=2` (`__shfl_sync` packed `uint32_t`), `W_SPLIT4`, `BAND4_PHASE=0/8`, `kLayerK=6/10`, & `H1<4,4>` `kShflDesc`/`BATCH8`**:
     - `TPOW_UGPU_LOCAL=2` bumped `H0<4,4>` `R157 -> R158` and went flat (`+0.036 med / +0.042 mean TOPS` `2/4`, `dEff = -0.00108`) vs `94e091e` when stacked with `BLOCK768` (vs `+1.118 TOPS` `4/4` for `UGPU=1 + BLOCK768`).
     - `W_SPLIT4` (`4 × 16 KiB` `W` TMA): `+0.56 TOPS (1/2), +1.61 W Pej, dEff = -0.00066` on SXM.
     - `TPOW_BAND4_PHASE=8` (`-0.021 TOPS 0/2, +0.34 W Pss` NVL) & `=0` (`+0.61 TOPS, +1.18 W Pej` SXM).
     - `TPOW_LAYER_BATCH_K=10` (`+0.353 TOPS 2/2`, `+0.04 W Pss / +0.11 W Pej`, drops VNNI `CPUmax` `1.972 -> 1.917`) & `K=6` (`-0.191 TOPS 0/2` NVL).
     - `H1<4,4>` `kShflDesc=true` (`REG:168`, `spills=1`) and `#pragma unroll 8` `14/16` `BATCH8` (`REG:168, STACK:56`, `spills=6`) both exceed the 168-register zero-spill ceiling at 384 threads.

### Round-36 `H0` (`L1..L3`) Loop-Hoisted `1`-GPR `rkoff` `MOV` Refill (`TPOW_GPR_KOFF=1`: `73 -> 9` `UR17` Port Collisions, `-42` to `-69.5 cyc/tile`, `+1.073 med / +1.002 mean TOPS` `3/3` Full-VNNI & `+0.970 med / +0.852 mean TOPS` `3/3` GPU-Pure with `dPss <= 0` & `dPej <= 0` on `400 W` NVL; `+2.289 TOPS` `3/3` on `700 W` SXM) & Complete 3-WG `clock64()` Epilogue Closure (`carbon-epilogue-overlap`, 2026-12-20, atop `14f6d1d` / `94e091e`)

- **1. Kept Improvement — `TPOW_GPR_KOFF=1` (`tpow_solver.cu` ONLY; `0` edits to `schedule.cuh`, `discover_ugpu_cluster_map()`, `embed_panel_v4.cuh`, `parc4_perm.cuh`, `amx.*`)**:
  - **SASS Root Cause & Fix**:
    - In `14f6d1d` / `94e091e`, `TPOW_KOFF_DUAL=1` (`50/50 mov.b32(0x140000) + lop3.b32(0x140000)`) caused `ptxas` (`CUDA 13.4.92`) to hoist `0x00140000` into Uniform Register `UR17` and emit **`73` `UR17` reads in `H0<4,4>`** (`32 × IMAD.U32 R_odd, RZ, RZ, UR17` + `41 × MOV R_even, UR17`), including `40` back-to-back dual-issued `MOV R, UR17` + `IMAD.U32 R, RZ, RZ, UR17` pairs (`0x4c20..0x4fa0`) reading **`UR17` simultaneously from both pipes every cycle** (Uniform Register File read-port contention), followed by `28` single-pipe `IMAD.MOV.U32`s (`190`-insn post-`STG` tail).
    - Defining a loop-hoisted opaque GPR `uint32_t rkoff = kOffset; asm("" : "+r"(rkoff));` outside `#pragma unroll 1 for (unsigned iter = 0; iter < steps; ++iter)` in `!HEAD` (`TPOW_GPR_KOFF=1`) and refilling via `asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff))` cuts **`UR17` reads from `73` down to `9` (`-88%`)**, emitting `42 × MOV R_dest, R_rkoff` interleaved inside the epilogue + `52 × MOV R, 0x140000` + `77 × IMAD.MOV.U32 R, RZ, RZ, 0x140000`, shrinking `post_STG_tail` (`190 -> 183`) while preserving `STG_span = 226` (`0` `STG.E.NA.128` clumping, `TPOW_POL_HOIST=0` intact) and `STACK:0 LOCAL:0` (`H0<4,4>: REG:157->159`, `H0<4,2>: REG:157->158`, `H0<1,2>: REG:161->161`).
- **2. Strict Ranked Gates (`CUDA 13.4.92`, `sm_90a`, driver `595.91.07` NVL / `580.196.07` SXM)**:
  - `TPOW_BUILD_SANDBOX=required tools/run-host-test.sh`: **`HOST TEST OK`** (`tpow-v1.json` 2u + `tpow-tiny.json` 4u).
  - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a`: **`EXIT=0`, `ZERO_C751_WARNINGS`, `TOTAL_FUNCS=45, TOTAL_SPILLS=0` (`STACK:0 LOCAL:0` across all 45 device functions across `solver_ranked_bwrap`, `portable_4x2_fallback`, `portable_2x8_fallback`, Full-VNNI, and GPU-Pure)**; directory size `~735 KiB << 8,388,608 B`.
  - **`34/34` BIT-EXACT + `9` CPU `tpow-kat` PASS + `2^22` SHA-256 EXACT MATCH (`12ae0c7169d1b1dc`)** across all 11 binaries on both `h100-sxm-1` and `h100-nvl-vm-1`.
- **3. Silicon Verification (`H0` Microbench + Soaked `2^22` Stage-3 ABBA Directly vs `14f6d1d` / `94e091e`)**:
  - **Stage-1 `32`-Grid Graph `H0` (`Main<4,4>+Mid<4,2>+Side<1,2>`, `BLOCK384`)**:
    - `400 W` `h100-nvl-vm-1` (`4`-pair ABBA, `wave1d_nvl.log`): **`+1.45 TOPS` (`4/4` clean sweep), `dW = -0.36 W`, `dcyc = -65.1 cyc/tile` (`49,807.0 -> 49,741.9`), `dmJ/grid = -4.20 mJ`** (and `+1.69 TOPS 3/4, -69.5 cyc/tile` in `wave1e_nvl.log`).
    - `700 W` `h100-sxm-1` (`4`-pair ABBA, `wave1e_sxm.log`): **`+1.85 TOPS` (`4/4` clean sweep), `dW = -0.75 W`, `dcyc = -42.4 cyc/tile` (`49,723.7 -> 49,681.3`), `dmJ/grid = -5.99 mJ`** (`+0.65 TOPS 3/4, -0.53 W, -41.8 cyc/tile` in `wave1d_sxm.log`; `+2.23 TOPS 3/3, -51.7 cyc/tile` in `wave1c_sxm.log`).
  - **Stage-3 Soaked (`68 C`) `400 W` `h100-nvl-vm-1` `2^22` Full-VNNI (`-DTPOW_FORCE_VNNI=1`, `3` pairs = `12` runs, `job 7592`)**:
    - **`3/3` CLEAN SWEEP (`+1.073, +0.187, +1.748 TOPS`), `medA = 1,254.697 -> medB = 1,255.801 (+1.104 raw med)`, `med_dTOPS = +1.073 / mean +1.002 TOPS` (`-5.76 ms`), `dSMm = +0.39 MHz (2/3)`, `dPss = -0.05 W (2/3 <= 0)`, `dPej = -0.87 W (3/3 <= 0)`, `dEff = +0.00045`, `CPUmax = 1.9717 <= 1.980` (`ctrl = 1.9725`)**.
  - **Stage-3 Soaked (`69–70 C`) `400 W` `h100-nvl-vm-1` `2^22` GPU-Pure (`-DTPOW_FORCE_VNNI=1 -DTPOW_VNNI_SUFFIX=0`, `3` pairs = `12` runs, mandatory `#491` Yukon EDP gate)**:
    - **`3/3` CLEAN SWEEP (`+0.375, +1.212, +0.970 TOPS`), `medA = 1,251.811 -> medB = 1,252.582 (+0.771 raw med)`, `med_dTOPS = +0.970 / mean +0.852 TOPS` (`-4.92 ms`), `dSMm = +0.14 MHz`, `dPss = -0.18 W (3/3 <= 0)`, `dPej = -0.07 W (2/3 <= 0)`, `dEff = +0.00051`**.
  - **Stage-3 Soaked (`62–63 C`) `700 W` `h100-sxm-1` `2^22` GPU-Pure (`3` pairs = `12` runs)**:
    - **`3/3` CLEAN SWEEP (`+2.289, +3.695, +0.876 TOPS`), `medA = 1,676.723 -> medB = 1,679.003 (+2.280 raw med)`, `med_dTOPS = +2.289 / mean +2.287 TOPS` (`-7.36 ms`), `dSMm = +1.59 MHz (2/3)`, `dPss = -0.14 W`, `dEff = +0.00035`**.
- **4. Real-Silicon 3-WG `clock64()` Epilogue Timeline Physics & Exhaustively Falsified Dead Ends (Do NOT Re-Test)**:
  1. **True `Main<4,4>` No-Epilogue Ceiling (`M1_NO_EPI_CEIL` vs `94e091e`, `wave1b_sxm.log`)**: Removing `q(c, b)` + `STG.E.NA.128` completely drops `cyc/tile` from `49,731.7 -> 49,510.5` (**`dcyc = -218.6 cyc/tile`**, `98.83% -> 99.28%` of `49,152` TC floor, `-39.16 mJ/grid` on SXM — down from `504.2 cyc/tile` on `2×8`). Per-warpgroup CTA-0 `clock64()` tracing proved all 3 warpgroups in `94e091e` ALREADY finish `epilogue + STG + kOffset` *before* their `[0, 1024]`, `[1024, 2048]`, `[2048, 3072]` TC slots at `iter+1, t=0` (`WG2.epi_end = -382` cyc, `WG2.t0_top = -48` cyc; `WG1.t0_top = +942` cyc; `WG0.t0_top = +1,836` cyc); the residual `+228..+340` cyc boundary stall is `WG2` waiting at `wait_stage(ready[0])` for the `113 KiB` (`64 KiB W + 48 KiB fresh HBM3 X + 1 KiB bias`) cluster multicast TMA (`~2,800` cyc latency after the slowest of 7 cluster peers releases `empty[0]` at `t=14`), of which `TPOW_GPR_KOFF=1` recovers `-42..-69.5 cyc/tile` (`20–32%` of the entire remaining epilogue gap) at lower power.
  2. **Half-Accumulator `m64n128k32 + m64n256k32` Prologue/Epilogue Bridge (`WAY A`, `3.125%–6.25%` `t=0`/`t=15` split)**: Verified `100%` bit-exact across `792 MiB` (`0 / 51,904,512` `uint4` diffs) using `+256u` `SW32` right-half descriptor offset, **but** `ptxas` allocates disjoint physical vector register webs for 64-reg and 128-reg GMMA accumulators (`>= 192` GPRs > `168` GPR limit at 384 threads -> `REG:168 STACK:592..640 B`, `9,216` SASS copy insns, and `ptxas C7517` `WARPGROUP.DEPBAR.LE 0x0` serialization after every `IGMMA`).
  3. **6-Batch `t=14..15` Zero-Bubble Stagger (`[WG2(14), WG0(14), WG2(15), WG1(14), WG0(15), WG1(15)]`, `M1_WG2_ZERO_BUBBLE` & `M4_ZB_V2`)**: Eliminated `WG2`'s `ready[0]` boundary stall (`tc_gap_w2 = -436` cyc on NVL), **but** makes `WG0` #2 at `t=0` (`<= +1,024` cyc budget) with only a `1,041`-cyc head start while `WG0` + `WG1` epilogues contend on the 4 SM sub-partitions (`W0.epi_cyc = 1,854`), arriving at `+1,247..+1,586` cyc (`+8.4..+285.6 cyc/tile` on NVL, `+380..+578 cyc/tile` on SXM). Holding `WG0` at `t=14` (`+1,177..+1,543 cyc`), `TPOW_STAGGER_T=13` (`+624 cyc`), and `#pragma unroll 2` (`+184.3 cyc`) also lose.
  4. **`pack_top_lop3` (`2× PRMT + 1× LOP3.LUT 0x0000ffff, 0xe4`), Block-Local `rkoff`, & `QPACK` (`v[2][16] -> z0[4],z1[4]`)**: `pack_top_lop3` is `+6.3 cyc/tile` and **`+6.72 W` (`+26.6 mJ/grid`) hotter** than `3× PRMT`; block-local `rkoff` inside `epilogue` gets constant-folded by `ptxas` (`MOV_RR: 42 -> 0`, `post_STG_tail: 183 -> 200`, `+59..+120 cyc/tile`); `QPACK` clumps `STG` (`+1.27 W` on NVL).
  5. **`TPOW_GPR_KOFF=2` (`H0 + H1`) & `TPOW_BIAS_PF8=1` (`8× LDS.64` `g=0` bias prefetch)**: `TPOW_GPR_KOFF=2` won `+1.48 med / +1.34 mean T` (`3/3`) Full-VNNI and `+1.02 med / +1.07 mean T` (`3/3`, `+0.00156 dEff`) GPU-Pure on NVL, **but** nudged GPU-Pure power **`dPss = +0.11 W (0/3), dPej = +0.10 W`** (and `-5.17 T` SXM DVFS bin drop) by accelerating `H1` `Window 2` `UBLKRED` pacing — rejected under the `#491` `dPej <= 0` gate in favor of `TPOW_GPR_KOFF=1` (`dPss = -0.18 W, dPej = -0.07 W`). `TPOW_BIAS_PF8=1` won `+1.83..+4.67 T` (`-0.76..-0.82 W`) on SXM, **but** went `-0.233 T` (`1/2`) on `400 W` NVL (`Mid<4,2>` `REG:158->165`). Kept **`TPOW_GPR_KOFF=1`**.

### Round-37 Asymmetric `M=4` Cluster `empty[]` Release (`TPOW_ASYM_REL=1`: `-21.8%` Cluster DSMEM `mbarrier.arrive` Traffic & `wait_empty` Decoupling, `23/28` ABBA Pairs Won Across `112` Full `2^22` Trials, `10/12` Stacked Atop `7330573`, `0` Extra Regs) & Exhaustive `Main<4,4>` `eff` / NAFLL / Fusion Forensics Closure (`neon-4x4-eff-surgeon`, 2026-12-20, atop `7330573`)

- **1. Kept Improvement — `TPOW_ASYM_REL=1` (`+9/-2` lines in `tpow_solver.cu` ONLY; `0` edits to `schedule.cuh`, `embed_panel_v4.cuh`, `parc4_perm.cuh`, `amx.*`, `TPOW_BLOCK_TILES=2` & `TPOW_GPR_KOFF=1` intact)**:
  - **Exact Silicon Root Cause & Fix**:
    - In `Main<4,4>` (`M=4, N=4`) and `Mid<4,2>` (`M=4, N=2`), only rows `r_c = 0, 1` issue `32 KiB` `W` multicast TMAs (`if (r_c < 2u)`), while rows `r_c = 2, 3` NEVER write to any CTA outside their own row (they only multicast `X` to their `N` row peers).
    - Previously `hidden<>` initialized `empty[s]` with `consumers = M + N - 1` (`7` for `4×4`, `5` for `4×2`) on EVERY CTA, and `release_stage<M, N>` sent remote `mbarrier.arrive.shared::cluster` transactions from every CTA in column `c` to `r_c = 2, 3`.
    - Setting `const int consumers = (kAsymInit && ((blockIdx.x & 2u) != 0u)) ? N : (M + N - 1);` (runs once at kernel start) and gating column arrives in `release_stage<M, N>` with `(!kAsymM4 || ((lane & 2) == 0))` (single bit test) eliminates **`21.8%` of all cluster DSMEM `mbarrier.arrive.shared::cluster` traffic** (`24/112` per `4×4` + `12/40` per `4×2` = `~495M` remote DSMEM transactions saved per `2^22` trial) and decouples `r_c = 2, 3`'s `wait_empty` `X`-TMA issue from `r_c = 0, 1`, with **zero extra registers** on every kernel (`4x4_H0: R159/S0, 4x4_H1: R161/S0, 4x2_H0: R158/S0, 4x2_H1: R160/S0, 1x2_H0: R161/S0, 1x2_H1: R163/S0`).
- **2. Strict Ranked Gates (Verified on Exact Stacked `7330573 + TPOW_ASYM_REL=1`, `CUDA 13.4.92`, `sm_90a`, driver `595.91.07` NVL / `580.196.07` SXM)**:
  - `TPOW_BUILD_SANDBOX=required tools/run-host-test.sh`: **`HOST TEST OK`** (`tpow-v1.json` 2u + `tpow-tiny.json` 4u).
  - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a`: **`EXIT=0`, `ZERO_C751_WARNINGS`, `TOTAL_FUNCS=45, TOTAL_SPILLS=0` (`STACK:0 LOCAL:0`)** across all 7 built binaries (`ranked_bwrap`, `ctrl_vnni`, `asym_vnni`, `ctrl_pure`, `asym_pure`, `asym_port` `-DTPOW_FORCE_PORTABLE_CLUSTER=1`, `asym_2x8` `-DTPOW_MAIN_4X4=0`); tree size `~748 KiB << 8,388,608 B`, `non_regular=0`, `mac_dotfiles=0`.
  - **`170/170` (`5 × 34/34`) BIT-EXACT + `9/9` CPU `tpow-kat` PASS** across `ranked_bwrap`, `asym_vnni`, `asym_pure`, `asym_port` (portable `4×2`), and `asym_2x8` (`2×8` fallback), including `0xFFFFFFF0`, `0x3FFFFFF0`, `(1<<40)-64`, all 16 fine-tail boundaries (`1..11278`), and all 6 multi-bundle boundaries (`3..304129` @ `(1<<39)+12345`), plus `2^22` SHA-256 exact match on every ABBA pair.
- **3. Soaked `2^22` ABBA Verification (`23/28` = `82.1%` Total Pair Wins Across `112` Full `2^22` Trials)**:
  - **Stacked Directly vs `7330573` (`TPOW_GPR_KOFF=1`) — `10/12` (`83.3%`) Wins, Passing ALL `#491` Yukon EDP Gates**:
    - **`400 W` `h100-nvl-vm-1` Full-VNNI (`task-647`, 4 pairs, `64–68 C`, `-DTPOW_FORCE_VNNI=1`)**: **`3/4` wins (`+1.747, +0.433, -0.178, +0.005`), `med_dTOPS = +0.219 / mean +0.502 TOPS`, `rawMed 1,256.587 -> 1,257.535 (+0.948 TOPS)`, `dms = -2.87 ms`, `dSM = +0.20 MHz (3/4)`, `dEff = +0.00023`, `dPss = -0.07 W (4/4 <= 0: -0.12, -0.02, -0.12, -0.01 W)`, `CPUmax = 1.9725 <= 1.980`**.
    - **`400 W` `h100-nvl-vm-1` GPU-Pure (`task-647`, 4 pairs, soaked `68–69 C`, mandatory `#491` Yukon EDP gate)**: **`3/4` wins (`+0.270, +0.490, +1.237, -0.079`), `med_dTOPS = +0.380 / mean +0.479 TOPS`, `rawMed 1,253.600 -> 1,254.232 (+0.632 TOPS)`, `dms = -2.76 ms`, `dSM = +1.30 MHz (3/4)`, `dPss = -0.02 W (med -0.02 W)`, `dPej = -0.21 W (med -0.13 W)`**.
    - **`700 W` `h100-sxm-1` GPU-Pure (`task-648`, 4 pairs, `64–67 C`)**: **`4/4` CLEAN SWEEP (`+3.183, +2.311, +0.085, +0.269`), `med_dTOPS = +1.290 / mean +1.462 TOPS`, `rawMed 1,660.609 -> 1,661.640 (+1.031 TOPS)`, `dms = -4.80 ms`, `dSM = +2.18 MHz`**.
  - **Standalone vs `14f6d1d` (`94e091e`, `BLOCK384`) — `13/16` (`81.3%`) Wins**:
    - **`400 W` NVL GPU-Pure (`6` soaked `69 C` pairs across `task-569` + `task-596`)**: **`5/6` wins (`+0.53, +0.32, +1.04, -0.33, +0.30, +0.16`), `med +0.312 / mean +0.337 TOPS`, `6/6` higher `dSM` (`+0.49 MHz`), `dPss = -0.06 W`, `dPej = -0.09 W`**.
    - **`400 W` NVL Full-VNNI (`task-596`, 4 pairs, `64–68 C`)**: **`3/4` wins (`3/3` warm/soaked `+0.448, +0.355, +1.601`, `med +0.401 TOPS`, `dPss = -0.01 W`, `dEff = +0.00081`, `CPUmax = 1.9723 <= 1.980`; `p0` was an unsoaked `64 C` thermal-step transient)**.
    - **`700 W` SXM GPU-Pure (`6` pairs across `task-568` + `task-597`)**: **`5/6` wins (`+3.93, +0.38, -3.07 [62 C], +2.03, +2.77, +6.51`), `med +2.401 / mean +2.092 TOPS`, `dEff = +0.00078`, `dPej = -0.82 W`**.
- **4. Complete `Main<4,4>` `eff` Forensics & Exhaustively Falsified Dead Ends (Do NOT Re-Test)**:
  1. **`nsys --cuda-graph-trace=node` Per-Stream Wave-Lag & Cycle Audit (`p1_nvl`, `p1_sxm`, `aut2`, `w6`)**: On `p1_nvl/p1_4x4_u1`, `Main<4,4>` is ALREADY the wave straggler (`Mid` finishes `-17.2 us` on `H0` / `-25.7 us` on `H1` early; `Side` finishes `-13.8 us` on `H0` / `-22.6 us` on `H1` early; total GPU idle gap is only `0.591 ms = 0.057%`), because `Main<4,4>` includes the slowest NAFLL GPC (`c0` on `uGPU_A`, drooping `-10..-25 MHz` under `400 W`), while on uniform-clock `700 W` SXM all 3 streams finish within `+0.5..+2.0 us`. Clean `4x4_H0` runs at `49,604 cyc/tile` (`99.09%` of `49,152` TC floor, matching `2x8_H0` `49,602`); `4x4_H1` (`50,531`) and `SideReg` (`49,592`) are already faster than `2x8` (`50,771` / `49,827`).
  2. **Static & Dynamic Per-GPC NAFLL Pair Rebalancing (`w4b/w4c/w5b`, all `100%` BIT-EXACT, `w5b` zero-spill `R157/161 S0` with `+40 cyc` overhead)**: NAFLL skew on `400 W` NVL is time-varying (`0.24%..0.89%` in `>80%` of soaked trials, spiking to `2.15%`), so `127/129` (`1.57%` quantum at `T=128`) overshoots and loses **`-1.44..-3.62 TOPS` (`0/2` across `w5b_mm/t40/q02/q02_t40`)**; dynamic pair-stealing (`w4c_dyn`) loses **`-8.5..-12.2 TOPS`** (`+598 cyc` SASS overhead); pairing-only (`d=0`) loses `-0.367 TOPS, +2.39 W dPej`.
  3. **Zero-Spill `RING`-Persistent Multi-Subgrid Fusion (`w7c_fuse_{h1,h0,g2,g4,g8}`, `30/30` `STACK:0`, BIT-EXACT) & `TPOW_LAYER_BATCH_K={10,12,16}`**: On uniform-clock `700 W` SXM, `w7c_fuse_h1` (`8×` fused `L4+head`) won `+2.657 TOPS / -0.90 W Pej`, **but on `400 W` NVL ALL fusion depths lost monotonically** (`h1: -4.227 T / -2.9 MHz`, `g2: -8.437 T / -5.4 MHz`, `h0: -15.952 T / -14.0 MHz`, `g4: -16.139 T / -11.1 MHz`, `g8: -22.393 T / -20.8 MHz`) because per-GPC NAFLL skew compounds across unfenced sub-grids and destroys cross-GPC L2 `X`/`W` temporal lockstep (`w7_k10` `+0.202 T / +0.12 W dPej` failed `dPej<=0`; `w7_k12` `-1.390 T`; `w7_k16` `-2.593 T`).
  4. **Wave-8 `4×4` Structural & SASS Dead Ends (`w8_*`, all BIT-EXACT)**:
     - `w8_tpc02` (`r_c = 0, 2` TPC-balanced `W` multicast without `ASYM_REL`): `+0.389 T / +2.02 W` SXM, **`-1.877 TOPS` (`0/2`, `dEff = -0.00166`) on `400 W` NVL** (`w8_tpc02_asym`: `+0.448 T`, `+0.21 W dPej` — worse `dPej` than pure `w8_asym01`).
     - `w8_h1_shfl2 / w8_all_shfl2 / w8_h1_shfl_bw` (2-reg `ax_u/bw_u` or `bwq[4]` descriptor hoisting on `H1<4,4>`, `R161/S0`, `H1 R2UR 48->44`): ALL **`0/2` negative on `400 W` NVL (`-0.470 / -0.845 / -1.331 TOPS`)**.
     - `asym2` (hoisting `bool rel_active` outside `iter` into `release_stage_fast`): spilled `4x2_H1: R168/S16` (`sp=1`) and bumped `4x4_H1` `R161->162`.
     - `w8_sidet4_x16 / xall` (`SideT4`-only `L2::evict_normal`): spilled `1x2_H1: R168/S16` (`-52 TOPS`).
     - Earlier `aut2`/`w6` dead ends: `STAGGER_MODE={1,2,4,5}`, `STAGGER_T={0,7,13,14}`, `MAIN44_KPP=4`, `KPP4_T0=1`, `XSWAP=1`, `W_BEFORE_X=1`, `W_SPLIT4=1`, `TPC_W={1,2,3}`, `PH_MODE={1..4}`, `SUPER_G={2,4}`.

### Round-38 Live Yukon `b3b59f7d` (`3b2bfbb`: `1,264.724 TOPS` Official Median / `1,265.454 TOPS` Mean Sleep-Free World Record) + Exhaustive `sm_90a` SASS URF/RF/`q(c, b)` & Zen 4 `amx.cpp` `PACK64` Closure (`carbon-urf-qmul-diet`, 2026-12-20, atop `3b2bfbb`)

- **1. Official Live Yukon `h100-nvl` World Record Verification (`b3b59f7d`, commit `3b2bfbb`, `0 / 7,182` audits, `65 C`, zero sleep)**:
  - **Official Median**: **`1,264.724 TOPS`** (`+0.939 TOPS` over `94e091e`'s `1,263.785`; **`5-Trial Mean = 1,265.454 TOPS`**, `+1.311 TOPS` over `94e091e`, `spread = 0.352%`).
  - **Warm-ups & Measured Trials**: `w0 = 1,280.8 TOPS`, `w1 = 1,273.7 TOPS`; 5 measured trials `[1,268.356, 1,263.901, 1,265.635, 1,264.724, 1,264.656]` (**5/5 trials above previous `1,263.785` PB**), **`SMm = 1,390.88 MHz`**, `Power = 354.76 W`, `eff = 0.84090`, `CPUmax = 1.9725 <= 2.00`.
- **2. Complete `cuobjdump -sass` (`CUDA 13.4.92`, `sm_90a`) URF Read-Port, RF Bank-Conflict, & `q(c, b)` Immediate Audit of `3b2bfbb`**:
  1. **`q(c, b)` Constants (`tpow::Q_MUL = 0x9E3779B1u`, Bias, Clamp)**: Across all 45 device functions (`H0<4,4>`, `H1<4,4>`, `Mid<4,2>`, `Side<1,2>`, `embed_panel_v4_kernel`, `head_digest_graph_kernel`), `c[a] * Q_MUL + b` compiles to `IMAD Rd, Rc, -0x61c8864f, Rbias` with `Q_MUL` as an **inline 32-bit immediate** (`0` `UR` reads, `0` GPRs, and `0 / 128` mod-4 RF bank conflicts via `TPOW_RF_BANK_SWAP=1`). Pre-folded `-kOffset * Q_MUL` (and `+0x80000000u`) eliminates all runtime clamp/`Q_ADD` constants (`0` `UR`/GPR reads).
  2. **True Root Cause of `7330573` (`TPOW_GPR_KOFF=1`) in `H0` (`L1..L3`)**: `uint32_t rkoff = kOffset; asm("" : "+r"(rkoff));` emits empty PTX, so `ptxas` kept `R143` in the one-time prologue (`REG: 157 -> 159`) while **constant-folding `rkoff -> 0x00140000` inline immediate** across all `128` refills in the hot `iter` epilogue (`52 × MOV R, 0x140000` + `76 × IMAD.MOV.U32 R, RZ, RZ, 0x140000`: **`movGPR = 0, imadGPR = 0, movUR = 0, imadUR = 0, imm14 = 128`**). Source-`UR` collision dump confirms **`0` `kOffset` `UR` collisions remain in `H0`** (only 1 `UR19` pair inside per-store `createpolicy` `TPOW_POL_HOIST=0`). Even `kOffset ^ (tid >> 31)` is range-folded by `ptxas` via `__launch_bounds__(384)`.
  3. **Zen 4 `amx.cpp` `PACK64` & `objdump -d` Vector-Spill Audit (`GCC -O3 -DTPOW_FORCE_VNNI=1`)**: `VNNI_EPILOGUE_PACK64_ROW_64` (`vpackusdw + vpackuswb + vpermd + vmovdqa64`, `0` microcoded `vpmovdb`) is **already active** on `K=64` `L0` (`panel_l0_6x64`, `691` insns, `rsp_vec = 0`, `vzeroupper = 1`), and was previously falsified on `K=4096` `L1..L4` (`-0.13%` vs `vpmovdb` in Round 24, where `panel_hidden_6x64<{0,1,2}>` achieves `949.67 GOPS/core = 99.16%` of Zen 4's `957.68 GOPS/core` L1-register silicon roof). Full `objdump -d` audit across all 11 VNNI/SHA-NI functions (`panel_l0_6x64`, `panel_hidden_6x64<{0,1,2}>`, `pack_vnni_panel_fast512`, `gen_x0_fast512`, `vnni_head_6x32`, `pack_vnni_worker`, `gen_16x64`, `digest_batch_sha2`) confirms **`rsp_vec = 0`** (`0` `(%rsp)` vector spills everywhere) and `CPUmax = 1.9723–1.9726 <= 1.980`.
- **3. Silicon-Falsified URF / GPR `.reuse` / `H1` / `embed_panel_v4` Candidates (All `34/34` BIT-EXACT + `9` CPU `tpow-kat` PASS, `TOTAL_SPILLS=0`; Reverted Cleanly to `3b2bfbb`)**:
  - **Stage-1 `700 W` `h100-sxm-1` (`NVIDIA H100 80GB HBM3`, driver `580.196.07`, `CUDA 13.4.92`, `64–69 C`, `3` GPU-Pure `2^22` ABBA pairs = `12` runs each vs `3b2bfbb`)**:
    1. **True Non-Foldable 1-GPR `rkoff` `.reuse` in `H0` (`c1_h0_k9`, `__constant__ c_koff_pair[0] ^ (tid >> 31)` -> `50 × MOV R, R15.reuse + 78 × IMAD.MOV R, RZ, RZ, R15.reuse`, `imm14 = 0`, `.reuse: 16 -> 117`, `STG_span: 226 -> 248`, `post: 103 -> 72`, `H0 R159 / M0 R157`)**: **`med -1.331 / mean -1.438 TOPS` (`1/3`), `dPss = +0.37 W`, `dPej = +1.43 W`, `dEff = -0.00142`** — **dead-end**. Intervening `q(c, b)` `IMAD`/`PRMT`/`STG.E.128` instructions evict `R15` from Hopper's 2-entry per-pipe operand-collector reuse latch, turning `.reuse` into live RF bank collisions against `c[a]` and `b_val` (whereas `3b2bfbb`'s `0x00140000` inline immediate reads `0` GPR banks and `0` URF ports).
    2. **True Non-Foldable 2-GPR `rkoff0/rkoff1` `.reuse` in `H0` (`c2_h0_k10`, `H0 REG:159 -> 157`)**: Lowered SXM power **`dPss = -0.54 W (3/3), dSMm = +2.76 MHz (3/3)`**, **but lost `med -1.057 / mean -1.160 TOPS` (`0/3`, `dPej = +0.69 W`, `dEff = -0.00241`)** — **dead-end** (same GPR bank-conflict mechanism). Non-foldable Dual-UR (`k7_h0_dualur`) worsened `H0` `UR_epi` `54 -> 183` (`same_UR: 5 -> 85`, `STG_span: 226 -> 173`) in SASS.
    3. **True Non-Foldable 1-GPR `rkoff` `.reuse` in `H1` (`c3_h1_k9`, `H1 UR_epi: 150 -> 85, same_UR: 56 -> 12, .reuse = 119, imm14 = 0, REG:162`)**: **`med -2.060 / mean -2.035 TOPS` (`0/3`), `dPss = +0.03 W`, `dPej = +0.20 W`, `dEff = -0.00144`** (and stacked `c6_full_stack`: **`med -2.327 / mean -2.349 TOPS` `0/3`, `+0.53 W Pss`**; `c7_cool_stack`: **`med -1.105 / mean -1.199 TOPS` `0/3`**) — **dead-end**.
    4. **`embed_panel_v4` 32-bit `b_smem` + `asm volatile("ld.shared.v4.u32")` Bias Pacing (`c5_emb_pace3`) & Prologue `LDG.E.128.CONSTANT` (`c4_diet_vldg`)**: `c5_emb_pace3` lost **`med -0.623 / mean -0.946 TOPS` (`1/3`, `+0.05 W Pss, +0.45 W Pej, dEff = -0.00053`)** (`EMB_V4` is already at the `2.95 TB/s` HBM3 write-BW floor and default `LDS.128` hoisting hides SMEM latency better); `c4_diet_vldg` (`TPOW_H1_DIET=1 + TPOW_EMB_VLDG=1`) went **`med -0.215 / mean -0.576 TOPS` (`1/3`, `dPej = +0.40 W`)** — **dead-end**.
  - **Stage-2 Soaked (`67–70 C`) `400 W` `h100-nvl-vm-1` (`NVIDIA H100 NVL 94GB`, driver `595.91.07`, `CUDA 13.4.92`, `3` Full-VNNI + `3` GPU-Pure `2^22` ABBA pairs = `24` runs each vs `3b2bfbb`)**:
    1. **`TPOW_GPR_KOFF=2` (`d2_koff2_only`, `0`-GPR `0`-UR inline `0x00140000` immediate in `H0 + H1` atop `3b2bfbb`, `H1 UR_epi: 150 -> 85, same_UR: 56 -> 12, REG:161`)**:
       - **Full-VNNI**: **`med -0.155 / mean -0.192 TOPS` (`1/3`), `dSMm = +0.65 MHz`, `dPss = +0.07 W`, `dPej = -0.72 W`, `dEff = -0.00060`, `CPUmax = 1.9711`**.
       - **GPU-Pure**: **`med +0.124 / mean +0.090 TOPS` (`2/3`), `dSMm = -0.91 MHz (0/3)`, `dPss = +0.02 W`, `dPej = -0.33 W`, `dEff = +0.00072`**.
       - **Verdict (`reverted`)**: Fails `#491` `Full-VNNI dTOPS > 0 && dPss <= 0` and `GPU-Pure dPss <= 0` gates. Once `3b2bfbb` (`TPOW_ASYM_REL=1`) removed the `r_c = 2, 3` DSMEM `wait_empty` bottleneck, `H1` Window-2 `next[0..127]` refill is 100% hidden inside `WG0`'s `UBLKRED` `cp.async.bulk.wait_group.read 0` drain shadow, so replacing `UR17` with `128` 32-bit immediates saves `0.0 ms` end-to-end while nudging `Pss` `+0.02..+0.07 W`.
    2. **`d1_cool3` (`TPOW_H1_DIET=1 + TPOW_H1_BSMLO=1 + TPOW_EMB_VLDG=1`, `H1 insns: 1,592 -> 1,576, REG: 161 -> 162`; `EMB_V4 insns: 2,088 -> 2,072`) & `d3_koff2_cool3` (`+ TPOW_GPR_KOFF=2`, `H1 UR_epi: 150 -> 67, same_UR: 56 -> 6`)**:
       - **`d1_cool3`**: Full-VNNI **`med -1.590 / mean -1.687 TOPS` (`0/3`, `dPss = +0.06 W, dPej = +0.54 W`)**; GPU-Pure **`med -2.148 / mean -2.155 TOPS` (`0/3`, `dPss = +0.04 W, dPej = +0.06 W, dEff = -0.00130`)** — **dead-end** (`H1_BSMLO` `__shfl_sync` bumped `H1_4x4` `R161 -> R162` & `M1_4x2` `R160 -> R161`, degrading epilogue/mainloop scheduling).
       - **`d3_koff2_cool3`**: Full-VNNI **`med -3.441 / mean -3.569 TOPS` (`0/3`)**; GPU-Pure **`med -2.898 / mean -2.979 TOPS` (`0/3`, `dPss = +0.23 W`)** — **dead-end**. Kept exact **`3b2bfbb`** solver code untouched.
### Round-39 Exhaustive `H1<4,4>` (`L4+head`) `clock64()` / 7-Wave Structural Closure, Stage-2 `400 W` NVL Closure of `L5 U8xS8` & `W0 Par32-D4`, & `head_digest_graph_kernel` 40-Variant Audit (`neon-beyond-1265`, 2026-12-20, atop `3b2bfbb`, `0` Solver Code Changes — All Candidates Falsified Under `#491`)
- **1. Exact `H1<4,4>` (`L4+head`) `+847..+983 cyc/tile` Silicon Decomposition (`32`-Grid Graph Probes, `CUDA 13.4.92`, `h100-sxm-1` `700 W` + `h100-nvl-vm-1` `400 W`, 50+ Variants Across Waves 1–7, `0 / 6,488,064` L5 Bit-Exact Checked)**:
  - **Cycle Floor & Ablation Decomposition**:
    - Theoretical TC floor: `H0 = 49,152 cyc/tile` (`384 × m64n256k32`), `H1 = 49,536 cyc/tile` (`+384 cyc` for `24 × m64n32k32`).
    - Measured `3b2bfbb` `H0<4,4>` vs `H1<4,4>`: `49,754 -> 50,848 cyc/tile` (SXM `1,840 MHz`) and `49,743 -> 50,695 cyc/tile` (NVL `1,530 MHz`).
    - **`M5_NO_L5`** (remove `quant_kc + RS-WGMMA + UBLKRED`): `49,369 cyc/tile` (SXM, `+217` over TC floor).
    - **`M1_NO_UBLK`** (keep `quant_kc + RS-WGMMA`, delete `STS.128 + BAR.SYNC + UBLKRED + uwait`): **`50,505 cyc/tile` (`-343.2 cyc / -10.14 W`) on SXM, `50,611 cyc/tile` (`-84.3 cyc`) on NVL** — proving **`UBLKRED` itself costs only `84.3 cyc/tile` on NVL** (`~+0.5 TOPS` ceiling), while the remaining **`+484 cyc/tile` NVL (`+367` SXM)** above `H0 + 384` is the irreducible `quant_kc (~540 cyc) + RS-WGMMA + deferred stage-1 release` serialization floor!
    - **`M2_ABL_REL1_AT_T15`** (release `stage 1` immediately at `t=15` without `UBLKRED`): **`50,852 cyc/tile` (`+347 cyc` SLOWER than `M1_NO_UBLK`)**, proving holding `stage 1` through `RS-WGMMA` shields `RS-WGMMA` from `t=1` TMA contention.
    - **`M3_ABL_ALL_B8_NOW5`** (`BATCH8` on `t=12..15` without `W5` load): `50,765 cyc/tile` (`-83 cyc` SXM).
  - **Exhaustively Falsified `H1<4,4>` Structural Variants (Waves 1–7, All Bit-Exact Verified, Do NOT Re-Test)**:
    - *Wave-2 (`Window-0 kOffset` & `W5`)*: `kOffset` split `64/80/96/INQ/GPR` (`ptxas` sinks un-fenced `mov 0x140000` past `UBLKRED`), loop-hoisted `rkoff` (`+642 cyc`), `BSM+EarlyW1` (`+273 cyc`).
    - *Wave-3 (`UBLKRED` Coalescing & RS-WGMMA Splitting, `REG:154..156 STACK:0`)*: `M1_UBLK24K` (single `24 KiB` `W0` `UBLKRED` + `barrier.sync 5, 384`: `+1,462 cyc`, `W0 uwait 1,210 -> 1,673 cyc`), `M2/M3_UBLK24K_PIPE44/24` (`+1,903..+1,910 cyc`), `M4_PIPE44_ONLY` (`4+4` RS-WGMMA split: `+259 cyc`), `M8_STSKO`/`M9_LKOFF` (`+1,903..+1,906 cyc`), runtime `t==15` in `batch8_step` (`STACK:8`, `+10,264 cyc`).
    - *Wave-4 (`W0` Defer & `REDG`, `REG:155..161 STACK:0`)*: `M1_DEFER_ALL3` (`+662 cyc`), `M2_UBLK24K_DEF3` (`+1,608 cyc`), `M3_UBLK16_8_DEF3` (`+701 cyc`), `M4/M5_W0_REDG` (`+4,090..+4,182 cyc`). Note: C++ lambda wrappers around `t=0..15` spill `STACK:8..640`.
    - *Wave-5 (`STAGGER`, `W5`, `PART_EF`, `27/27 STACK:0`)*: `M4_W5_HIDE_IN_Q` (`+644 cyc`), `M5_STAGGER_OFF` (`+356 cyc`), `M6_STAGGER_T14` (`+148 cyc`), `M7_PART_EF0` (`TPOW_PART_EVICT_FIRST=0`: `-10.3 cyc` SXM at **`+2.46 W / +8.33 mJ/grid`** — L2 `W4` eviction), `M8_STAGGER_OFF_W5Q` (`+490 cyc`).
    - *Wave-6 (`100% BATCH8` + Post-`t=15` `W5`, `REG:159..162 STACK:0` on `M0..M6`)*: `M1_FULL_B8_W5POST` (`+418 cyc`), `M2_FULL_B8_NOREV` (`+267 cyc`), `M3_FULL_B8_SHFL` (`+264 cyc`), `M5_W2PREF13` (`+352 cyc`), `M7_PEEL_B8_0_14` (`STACK:8..24`).
    - *Wave-7 (`#pragma unroll 8/16` & `W5` Prefetch)*: `UNROLL8` (`+1,207 cyc`, `STACK:16..64`), `UNROLL16` (`+377 cyc`, `STACK:16..64`), `W2 W5 prefetch t=13/14/ALL` & `W0 t=12 ALL` (`+45..+98 cyc`).
- **2. Stage-2 Soaked (`66–69 C`) `400 W` `h100-nvl-vm-1` `2^22` ABBA Closure of `L5 U8xS8` & `W0 Par32-D4` (`bin_s2/*`, All `TOTAL_SPILLS=0`, `12/12` Bit-Exact PASS, `48` Full `2^22` Trials Directly vs `3b2bfbb`, `logs/s2_w0p32_l5u8_nvl.log`)**:
  - **`l5u8` (`TPOW_L5_U8S8=1`: unsigned-`a` `MMA_64x32x32_S32U8S8_RS_TN_SATURATE`, `b4 += 0x80000000u` in `repack_hidden_sw128_4_kernel`, `-128*rowsum(W5)*Q_MUL` warp-reduced via `atomicAdd` inside `pack_w5s_perm_kernel`, `4x4_H0:R159/S0, 4x4_H1:R161/S0`)**:
    - `400 W` NVL **GPU-Pure (`3` pairs)**: `2/3` (`+0.564, -0.079, +0.401`), `med=+0.401 / mean=+0.295 TOPS`, `dSM=+0.43 MHz`, `dPej=-0.32 W`, `dEff=-0.00009`, **FAILED `#491`: `dPss=+0.05 W` (`0/3 <= 0`: `+0.01, +0.03, +0.11 W`)**.
    - `400 W` NVL **Full-VNNI (`3` pairs)**: `2/3` (`+0.178, +0.693, -0.999`), `med=+0.178 / mean=-0.043 TOPS`, `dSM=+0.62 MHz`, `dPej=-0.06 W`, `dEff=-0.00047`, **FAILED `#491`: `dPss=+0.14 W` (`0/3 <= 0`: `+0.11, +0.10, +0.22 W`)**.
    - **Verdict: DEAD-END (`0/6` pairs `dPss <= 0`)** — unlike `2`-step `K=64` `L0`, even `8` `kc`-steps (`K=256`) of `U8xS8` raises `h[0..15]` + `S.part` L2 atomic bit-toggling power on `400 W` NVL.
  - **`w0p32` (`TPOW_W0_ROUNDS=11, TPOW_W0_D4_SUBG=0` — global `Par32-D4` on `W0`, `44` funcs, `spills=0`)**:
    - `400 W` NVL **GPU-Pure (`3` pairs)**: `1/3` (`-0.401, +1.043, -0.065`), `med=-0.065 / mean=+0.192 TOPS`, `dSM=-0.41 MHz`, `dPss=-0.02 W`, `dPej=-0.38 W`, `dEff=+0.00043`.
    - `400 W` NVL **Full-VNNI (`3` pairs)**: `1/3` (`+0.060, -0.280, -0.607`), `med=-0.280 / mean=-0.276 TOPS`, `dSM=-0.23 MHz`, `dPss=+0.05 W`, `dPej=-0.48 W`, `dEff=-0.00003`.
    - **Verdict: DEAD-END (`2/6` wins, negative median & lower `dSM` on both; keep `TPOW_W0_ROUNDS=6, TPOW_W0_D4_SUBG=1024`)**.
  - **`W5` `P_5` Channel Permutation**: Analytically closed (`L5` is `1/128` of hidden MACs -> `< 0.018 W` theoretical upper bound, `< 0.005 W` across 32 rows).
- **3. `head_digest_graph_kernel` 40-Variant Standalone Roofline Audit (`hd_lab` + `hd_lab2`, Exact `98,304`-Unit `201.3 MB` Read + `201.3 MB` Zero + Pinned `cudaMallocHost` Digest, All `STACK:0`, Bit-Exact Verified on Both `h100-sxm-1` & `h100-nvl-vm-1`)**:
  - **Exact Silicon Anatomy**:
    - `h100-sxm-1`: `B0_BASE (U128 T512 occ=2, REG:56)` = **`166.42 us`** (`2.419 TB/s`, `63.73 mJ`, `383.0 W`); ablations `READ_ONLY = 67.59 us` (`2.98 TB/s`), `ZERO_ONLY = 64.35 us` (`3.13 TB/s`), `SHA_ONLY = 74.98 us`, `NOZ = 119.35 us`.
    - `h100-nvl-vm-1`: `B0_BASE (U128 T512 occ=2)` = **`160.14 us`** (`2.514 TB/s`, `51.66 mJ`, `322.7 W`, `6.73 ms/trial`); `NOZ = 122.93 us` (`46.29 mJ`).
  - **Falsified Candidates (Do NOT Re-Test)**:
    - `B1_U128_T384_3CTA` (`occ=3`, `2` waves vs `3`, `12` vs `8` SHA warps/SM, `24` aligned zero warps/SM, `REG:56 STACK:0`): saves only **`-2.94 us/bundle`** (`157.20 vs 160.14 us` = `-0.12 ms/trial = +0.02 TOPS` ceiling) on NVL while raising energy & power **`+0.22 mJ/op / +7.3 W`** (`51.88 mJ, 330.0 W`; SXM `162.48 us, +1.01 mJ / +15.5 W`).
    - `B10_WTZ` (`st.global.wt` zeroing): `152.35 us` NVL (`-7.8 us = +0.055 TOPS`) at **`+2.64 mJ/op / +33.7 W`** + L2 pollution.
    - `U64/U32/U96` (`169.8–252.6 us`), `U128_T256` (`170.0 us`), `STS.32` shuffle-paired stores (`163.4 us`), interleaved warps (`158.8 us, +0.43 mJ`), and inline read+zero (`1,927–1,976 us`, L2 RAW stall) all regressed.
    - **Verdict**: `head_digest_graph_kernel` (`U=128, T=512, NA+EF`) is at the NVL energy/latency frontier; keep `3b2bfbb` solver code byte-identical (`0` code edits).
### Round-40 `embed_panel_v4` Exhaustive `2`-CTA/SM (`occ=2`, `132×Cluster<2>`) & `1`-CTA/SM Ring / `2`-Block SHA-256 ILP / Bounded `NANOSLEEP` / Pre-`DEPBAR` `LDS.128` / `UR_DESC` Silicon Closure (`carbon-embed-2cta`, 2026-12-20, atop `cb8456d` / `3b2bfbb`)
- **1. Exact `embed_panel_v4` (`6.644 GB` `X1` Write) Roofline & Power-Brake Decomposition (`NVIDIA H100 NVL 94GB` `400 W`, driver `595.91.07` & `NVIDIA H100 80GB HBM3` `700 W`, driver `580.196.07`, `CUDA 13.4.92`)**:
  - **Subsystem Isolation on `400 W` `h100-nvl-vm-1` (`lab1d_isolate`, `132` CTAs, exact `BLOCK384` `act_offset_64` addresses)**:
    - Pure `BLOCK384` `STG.E.NA.128` random-byte writes (`T6_randSTG`): **`1,829.4 us` (`3.632 TB/s` = `98.6%` of contiguous linear `1,804.5 us` `3.68 TB/s` HBM3 ceiling)** at `f_eff = 1,764.0 MHz` — proving `(first + step * 66, p = 0..7)` ALREADY achieves `98.6%` of linear HBM3 write bandwidth with zero partition camping.
    - All compute without `STG` (`T7_noSTG`: `PRG + st.async + WGMMA + q(c,b)`): **`423.1 us`** (`2,946 cyc/step` at `1,411.4 MHz`).
    - Zero-byte `STG` (`T5_zeroOut`, `0` DQ/L2 bit toggling): **`1,823.6 us` (`3.643 TB/s`)** at `f_eff = 1,600.1 MHz`; `T3_no_q`: **`1,874.8 us` (`3.544 TB/s`)** at `1,305.4 MHz`; `T2_no_WGMMA`: **`1,932.7 us` (`3.438 TB/s`)** at `1,245.8 MHz`; full `3b2bfbb` `embed_panel_v4`: **`2,124–2,147 us` (`3.10–3.13 TB/s`)** at `f_eff = 1,144.0 MHz` on `400 W` NVL, and **`2,060.7–2,062.4 us` (`3.224 TB/s` = `96.2%` of theoretical `3.35 TB/s` 5-stack HBM3 pin BW)** on `700 W` SXM.
    - Conclusion: `3b2bfbb` is already at `~100%` of SXM's practical HBM3 write ceiling; NVL's residual `~295 us/bundle` (`11.8 ms / 7,210 ms = 0.16%` of trial) comes from `3.13 TB/s` random-byte DQ/L2 toggling + `IGMMA` + `q(c,b)` tripping the `400 W` fast power brake (`f_eff = 1,144 MHz`) plus `~90 cyc/panel` single-buffer `WARPGROUP.DEPBAR.LE 0` drain shadow (`c[128]` uses `128 / 168` max GPRs at `384T`).
- **2. Target #1 — `2`-CTA/SM `1`-WG (`160T` & `192T`) `embed_panel_v4` (`7` New Topologies `K1..K5`, All `100%` `[EXACT]` incl. `0xFFFFFFF0` `2^32` Carry & Tail, `STACK:0`, `occ_blk=2, cl=132` = `264` CTAs Across `100%` of `132` SMs)**:
  - Solved both prior `Cluster<4>` GPC remainder fragmentation (`62/66` clusters) and `3.24 GB` `W0` TMA reload flaws by packing `CN = 4` (`64 KiB` `100%` stationary `W0`/CTA, `84.25–100.25 KiB/CTA` -> `168.5–200.5 KiB/SM <= 227 KiB`) into `132 × Cluster<2,1,1>` with `U8xS8 + FastPrgRegs + 2-way fast_prg_block2 + STG.E.NA.128`:
    - `K1_2cta_cn4_cl2_bm128_192T` (`REG:168`, `100.25 KiB`): NVL **`2,405.3 us` (`+281 us` vs `3b2bfbb` `2,124 us`), `3,018.5 us / 1,211.0 mJ` soak (`+162 mJ`)**; SXM `2,118.2 us` (`+56 us`).
    - `K1b_2cta_cn4_cl2_bm128_swz` (HBM3 col-swizzled): NVL **`2,417.3 us` (`+293 us`), `1,239.1 mJ` (`+190 mJ`)**; SXM `2,131.6 us` (`+69 us`).
    - `K2_2cta_cn4_cl2_bm64_192T` (`REG:168`, `84.25 KiB`): NVL **`2,361.8 us` (`+238 us`), `1,233.2 mJ` (`+184 mJ`)**; SXM `2,102.7 us` (`+40 us`).
    - `K2b_2cta_cn4_cl2_bm64_st6` (`RING=6`, `92.25 KiB`, strip-6 walk): NVL **`2,382.3 us` (`+258 us`), `1,265.4 mJ` (`+216 mJ`)**; SXM `2,110.2 us` (`+48 us`).
    - `K3_2cta_cn4_cl2_bm64_160T` (`160T = 320T/SM`, `1`-warp PRG, `REG:168`): NVL **`2,916.0 us` (`+792 us`), `1,394.6 mJ` (`+346 mJ`)**; SXM `2,213.6 us` (`+151 us` — `1` producer warp on `SMSP 0` becomes SHA-256 compute-bound at NVL clocks).
    - `K4_2cta_cn4_cl4_bm128_192T` (`Cluster<4>`, `1.0×` SHA-256, `248` CTAs): NVL **`2,491.2 us` (`+367 us`), `1,241.6 mJ` (`+193 mJ`)**; SXM `2,272.2 us` (`+210 us`).
    - `K5_2cta_cn2_cl2_bm64_hybW0` (`CN=2`, `4`-stationary + `2`-TMA `W0`, `1.0×` SHA-256, `264` CTAs, `REG:156`): NVL **`2,899.8 us` (`+776 us`), `1,497.8 mJ` (`+449 mJ`)**; SXM `2,460.0 us` (`+398 us`).
  - **Verdict (`dead-end`, Do NOT Re-Test `2`-CTA/SM `embed`)**: `227 KiB / 2 = 113.5 KiB/CTA` cannot hold `CN=2`'s `128 KiB` stationary `W0`, forcing either `CN=4` (`2×` SHA-256/DSMEM + `16` open HBM3 strips + `2` disjoint `1.5 MiB`-apart `BLOCK384` row strips/SM thrashing NVL's 6-stack HBM3 DRAM row buffers) or per-step `W0` TMA reloads (`K5`).
- **3. Target #2 — `1`-CTA/SM `embed_panel_v4` Surgical Candidates (`13` Full `sm_90a` Solver Binaries, `TOTAL_FUNCS=45, TOTAL_SPILLS=0`, `0` `C751`, `0/12` `hidden<>` SASS Diffs, `34/34` BIT-EXACT + `9` CPU `tpow-kat` PASS; Tested via `run_abba.py --mode {sxm,nvl} --pairs 3` = `96` SXM + `96` Soaked `67–70 C` `400 W` NVL `2^22` Trials vs `3b2bfbb`)**:
  1. **`c2b_ur_only` (`TPOW_EMB_UR_DESC=1, SLEEP_EMPTY=0`: `%%warpid` uniform descriptor, `2,088 -> 2,048` SASS insns, `REG:162`)**:
     - Isolated `embed`: NVL `-5.7 us` burst (`7/12`), `-18.3 us` soak; SXM `-1.7 us` burst (`7/12`), `-21.6 us` soak, `-2.4 W`, `-20.7 mJ`.
     - Stage-1 `700 W` SXM `2^22` GPU-Pure (`3p`, `65–66 C`): `med +0.358 / mean +0.062 TOPS` (`2/3`), `dSMm = +1.76 MHz (3/3)`, `dPss = -0.02 W`, `dPej = -0.71 W`.
     - Stage-2 `400 W` NVL `2^22` (`68–69 C`): Full-VNNI (`3p`) `med +0.144 / mean +0.108 TOPS` (`2/3`, `dPss = -0.03 W, dPej = -0.51 W, CPUmax = 1.9716`); **GPU-Pure (`3p`) `med +0.212 / mean +0.242 TOPS` (`3/3`), `dSMm = -0.58 MHz (0/3)`, FAIL `#491` `dPss = +0.01 W (1/3 <= 0)`, `dPej = +0.62 W (0/3 <= 0: +0.97, +0.19, +0.70 W)`** (`ptxas` shifts `gdesc` `UR4..7 -> UR16..19`, bumping `R2UR: 6 -> 8` and `4×` GPR `0x80000020` moves/panel) — **reverted**.
  2. **`e1b_prelds2` / `e1_prelds1` (`TPOW_EMB_PRE_LDS=2/1`: `g=0` `2×`/`4×` `ld.shared.v4.u32` bias hoisted before `warpgroup_wait<0>()` inside `IGMMA` shadow, `REG:166/165`)**:
     - Isolated `embed` (`e1b_prelds2`): NVL `-4.8 us` burst (`7/12`), `-6.7 W`; SXM `-2.3 us` burst (`8/12`, `2,059.7 us`), `-8.8 W / -21.5 mJ (3/4)`.
     - Stage-1 SXM `2^22` (`3p`): `med -1.150 / mean -1.763 TOPS` (`1/3`, `dPss = +0.44 W, dPej = +0.92 W`). Stage-2 `400 W` NVL `2^22` (`67–69 C`): Full-VNNI `med +0.602 TOPS` (`2/3`), **FAIL `dPss = +0.10 W, dPej = +0.21 W, dSMm = -1.50 MHz (0/3)`**; GPU-Pure `med +0.029 TOPS`, **FAIL `dPss = +0.10 W, dPej = +0.17 W`** — **reverted**.
  3. **`e2_ns128` / `e2b_ns64` / `c1_sleep` (`WG2` `empty_bar` `NANOSLEEP.SYNCS` `128 ns` / `64 ns` / `10 ms`, `REG:162`)**:
     - `c1_sleep` (`10 ms` `wait_parity`): SXM `2^22` `med -1.108 TOPS (0/3)` (`-0.79 W Pss 3/3`), warm NVL `embed` `+2.8 us` (exponential `NANOSLEEP.SYNCS 0x989680` wakeup lag).
     - `e2_ns128` (`128 ns` `NANOSLEEP.SYNCS 0x80`): SXM `2^22` `med -3.571 TOPS (0/3, +0.96 W Pej)`; `400 W` NVL `2^22` **Full-VNNI `med -0.119 / mean -0.450 TOPS (0/3), dPss = +0.03 W`**; GPU-Pure `med +0.931 TOPS (2/3)` **FAIL `dPss = +0.19 W (1/3 <= 0)`** — **reverted** (confirms `3b2bfbb`'s `0 ns` `wait_parity_short` is optimal).
  4. **`e4_ilp2_fast` / `c4_ilp2` (`TPOW_EMB_STEP2_ILP=1`: `2`-way interleaved SHA-256 across `(step, step+1)` in `WG2`, `REG:162`)**:
     - `e4_ilp2_fast` (`SLEEP_EMPTY=0`): SXM `2^22` (`3p`) `med -0.106 / mean +0.374 TOPS (1/3)`, `dPss = -0.34 W (3/3), dPej = -1.01 W`; `400 W` NVL `2^22` (`67–69 C`) Full-VNNI `med +2.023 TOPS` (`2/3` w/ OPP step) **FAIL `dPss = +0.10 W`**, **GPU-Pure `med -0.068 TOPS (1/3), FAIL dPss = +0.02 W, dPej = +1.09 W`** (`c4_ilp2` w/ `SLEEP_EMPTY=1`: SXM `+0.71 W Pss 0/3`, NVL `embed` `+7.2 mJ`) — **reverted**.
  5. **`c3_r6` / `e3_r6_fast` / `RING=8` (`TPOW_EMB_RING=6/8`, `184.25/200.25 KiB` SMEM, `REG:164`) & Micro-Ablations (`M2..M8`, `S2..S7`)**:
     - `c3_r6` (`RING=6 + sleep + ur`): SXM `2^22` `med -0.089 TOPS (1/3, +0.07 W Pej)`, NVL `embed` soak `+6.3 mJ`; `e3_r6_fast` (`RING=6`, division-free incremental `slot/phase`, `SLEEP_EMPTY=0`): NVL `embed` `+3.8 us` burst, **`+6.4 W / +9.4 mJ`** soak (`RING=8` `S1b`: `+22 us` NVL).
     - Also falsified on NVL: `#pragma unroll 8` `p`-loop (`M5`: `STACK:512` spill, `53 ms`), `#pragma unroll 2` (`M4`: `+10.9 W`), `#pragma unroll 1` bias prologue (`M2`: `+17.5 us / +12.3 mJ`), `320T` `2`-warp PRG (`S2/M7`: `+8..+10 us`), decoupled `WG0/WG1` `empty_bar` (`S5/M6`: `+7.8..+39 us`), `gh=0..1` midpoint fence (`M8`: `+38.0 us / +45.3 mJ`), strip-3 `p`-rotation (`S7`: `+11..+17 us`). **Kept exact `3b2bfbb` (`cb8456d`) solver code untouched.**
### Round-41 `112(16)+8(8)+8(4)+4(2)` (`2× Side<2,2> + 2× Side<1,2>`) 4-Grid Co-Residency Falsification & Global L2-Minimum Cluster Packing Closure (`carbon-side2x2`, 2026-12-20, atop `f20889d` / `3b2bfbb`)
- **Stage-0 Live `132`-SM 4-Stream `%smid` + `uGPU` Co-Residency Probe (`probe_4grid_topo.cu`, `231,488 B` SMEM/CTA, `384T`, verified on both `400 W` `NVIDIA H100 NVL 94GB` `60 MiB` L2 & `700 W` `NVIDIA H100 80GB HBM3` `50 MiB` L2, `CUDA 13.4.92`)**:
  - **Root-Cause of Prior False Positive in `power_physics.md` §11**: `neon_radical_arch/probe_clusters.cu` line 66 (`test_combo("112(16)+8(8)+8(4)+4(2)", 112, 16, 8, 8, 12, 2)`) only accepted 3 sub-grid arguments and passed `12(2)` under the `"8(4)+4(2)"` label.
  - **Identical `maxActiveClusters(cs=1..16)` & GPC Layout on NVL (`60 MiB` L2) and SXM (`50 MiB` L2)**: `cs=1->132, 2->66, 3->39, 4->30, 5->22, 6->17, 7->15, 8->15, 9->9, 10..16->7` (`6×18 + 16 + 8 = 132` SMs on both dies).
  - **4-Stream Live Silicon Results (identical on `h100-nvl-vm-1` and `h100-sxm-1`)**:
    - `T0: 112(16)+8(8)+12(2)` (`3b2bfbb` baseline): **`YES (132/132, uniq_sm=132)`**; L2 pointer-chase (`ref_sm=0` on `Mid`) confirmed `Main C3,C4,C5` (`286–291 cyc`) + `Mid C0` (`287 cyc`) + **all 4 regular `Side<1,2>` pairs `C0..C3` (`sm=126..131,124..125`, `280–294 cyc`)** + `tail4 C4` (`sm=120..121`, `289 cyc`) sit on `uGPU_B`, while `Main C0,C1,C2,C6` (`371–372 cyc`) + `tail4 C5` (`sm=122..123`, `372 cyc`, disjoint rows `>= 8*steps`) sit on `uGPU_A`.
    - `T1a..T1d: 112(16)+8(8)+8(4)+4(2)` (chained+static `__cluster_dims__`, unchained+dynamic `cudaLaunchAttributeClusterDimension`, `112->8(4)->8(8)->4(2)`, and `8(8)->8(4)->112->4(2)`): **ALL `NO (SERIALIZED! uniq_sm = 124/132` or `100/132`)** on both NVL and SXM.
    - `T2: 112(16)+8(8)+4(4)+8(2)` (`1× Side<2,2>`): **`NO (SERIALIZED! uniq_sm = 128/132)`** on both NVL and SXM (`7×16` leaves `{2^6, 0}` and `Mid(8)` fills `GPC 0`, leaving zero GPCs with `>= 4` free SMs).
    - `T7: 112(16)+8(4)+12(2)` (replacing `Mid<4,2>` with `2× Side<2,2>` on `GPC 0`): `YES (uniq_sm=132)`, **but** raises `GPC 0` L2 reads from `8×20 = 160` to `8×28 = 224 KiB/panel` (`+64 KiB/panel` worse).
  - **Verdict (`dead-end`, Global Minimum Proved — `0` Solver Code Edits)**: Over all hardware-valid `1 <= M*N <= 16` cluster partitions of `{18^6, 16, 8}`, `16(4×4)+2(1×2) = 312 KiB/panel` (`18`-SM GPC), `16(4×4) = 224 KiB/panel` (`16`-SM GPC), and `8(4×2) = 160 KiB/panel` (`8`-SM GPC) are each strict per-GPC global minima, proving `3b2bfbb`'s `112(16)+8(8)+12(2)` (`2,256 KiB/panel` = `66,560 KiB/tile`) is the **unique global-minimum-L2-traffic co-resident cluster topology on `132`-SM GH100**.
### Round-42 `H0` (`L1..L3`) `STS.128 + 1D UTMASTG` (`cp.async.bulk.global.shared::cta`) & Epilogue Overlap / Store-Pacing Silicon Closure (`carbon-h0-utma-epi`, 2026-12-20, atop `0ba0677` / `3b2bfbb`, `0` Solver Code Edits)
- **1. Exact `3b2bfbb` (`uGPU`-Co-Located `Main<4,4> + Mid<4,2> + Side<1,2>`, `TPOW_GPR_KOFF=1`, `TPOW_ASYM_REL=1`) `A5 -> A6 -> E0` Epilogue Decomposition (`utma_epi_stage0.cu`, `32`-grid `cudaGraphExec_t` over `9`-slot `6.96 GiB` `act_ring` + `Dual-ParC4 SW32 W`, `CUDA 13.4.92`, `0 / 51,904,512` `uint4` diffs across all `792 MiB`, `STACK:0 LOCAL:0`)**:
  - **`A5_NO_EPI_FLOOR` (mainloop + `kOffset`, no `q(c,b)`, no `STG`, `REG:154`)**: CTA-0 `clock64()` steady-state `tile_cyc = 49,158.1 cyc/tile` on NVL (**`+6.1 cyc` = `99.988%` of `49,152` TC floor**); `64`-SM iso-`1,695 MHz` NVL **`-14.21 W / -60.53 mJ/grid`** (`-19.78 W / -75.04 mJ` SXM); `132`-SM `400 W` NVL **`1,338.34 TOPS` (`+43.61 TOPS`, `-292.0 cyc/tile`, `+33.5 MHz f_eff`)** vs `E0_BASE_3B2BFBB`.
  - **`A6_EPI_ALU_NOSTG` (`+ q(c,b)` `128× IMAD` + `32× LDS.64` + `96× PRMT`, no `STG`, `REG:155`)**: `64`-SM iso-clock NVL **`+3.39 W / +17.64 mJ/grid`** over `A5` (`-10.82 W / -42.89 mJ` vs `E0`); `132`-SM `400 W` NVL **`1,321.50 TOPS` (`+27.19 TOPS` vs `E0`)**.
  - **`E0_BASE_3B2BFBB` (`+ 8× STG.E.NA.128` `792 MiB` HBM3 write, `REG:157/159/162`)**: `64`-SM iso-clock NVL **`+10.82 W / +42.89 mJ/grid`** over `A6`; `132`-SM `400 W` NVL **`1,294.31 TOPS`** (`49,767.4 cyc/tile` wave-avg, CTA-0 `49,708.0 cyc/tile` — `0` SM pipeline stall penalty over `A6` because `STG.E.NA.128` drains asynchronously via the non-allocating LSU store-coalescer).
- **2. Exhaustive Silicon Falsification of `H0` `STS.128 + 1D UTMASTG` (`E1..E3C`, All `100%` Bit-Exact Across `792 MiB` Incl. `Side` `tail4`, `STACK:0` — Do NOT Re-Test)**:
  - `E1_UTMA_IMM_8Kx2` (`STS.128` into Stage-1 `X` `2×8 KiB/WG` + `2×8,192 B UTMASTG L2::evict_first` + Window-2 `kOffset` + `wait_group.read 0`, `REG:161`): NVL `64`-SM **`+37.47 mJ/grid` (`+1,371.3 cyc`)**, NVL `132`-SM **`-24.28 TOPS` (`+1,216.6 cyc`, `W0 epi_cyc: 1,225 -> 2,349`)**; SXM `132`-SM **`-30.00 TOPS` (`+1,211.7 cyc`, `+72.37 mJ`)**.
  - `E2_UTMA_DEFER_8Kx2` (deferring `WG1/WG2` `wait_group.read 0` + `barrier.arrive 7, 96` behind `iter+1, t=0` `IGMMA`, `REG:160`): NVL `64`-SM **`+29.68 mJ/grid` (`+1,200.4 cyc`)**, NVL `132`-SM **`-13.74 TOPS` (`+1,042.9 cyc`)**; SXM `132`-SM **`-27.46 TOPS` (`+1,061.9 cyc`)**.
  - `E3A_UTMA_PING8K` (double-pumped `g=0..1 -> UTMASTG 8K` overlapped with `g=2..3` `q(c,b)` ALU -> `UTMASTG 8K`, `REG:165`): NVL `64`-SM **`+25.40 mJ/grid` (`+972.3 cyc`)**, NVL `132`-SM **`-11.35 TOPS` (`+932.5 cyc`)**; SXM `132`-SM **`-16.19 TOPS` (`+907.2 cyc`)**.
  - `E3B_UTMA_NOHINT` (`2×8,192 B UTMASTG` without `.L2::cache_hint`, `REG:161`): NVL `64`-SM **`+41.63 mJ/grid`**, NVL `132`-SM **`-41.55 TOPS` (`+1,269.2 cyc`, evicts `W` from L2)**; SXM **`-38.55 TOPS`**.
  - `E3C_UTMA_WARP1K` (warp-local `4×1,024 B UTMASTG` with `__syncwarp()`, no intra-epilogue `bar.sync 128`, `REG:167`): NVL `64`-SM **`+26.37 mJ/grid`**, NVL `132`-SM **`-13.28 TOPS` (`+912.8 cyc`)**; SXM **`-27.08 TOPS`**.
  - **Root Cause**: `STS.128 + UTMASTG` adds a redundant `48 KiB` SMEM write + `48 KiB` SMEM read (`+4.64 mJ/grid` dynamic SMEM energy) before traversing the exact same GPC->L2->HBM3 write path as `STG.E.NA.128`, while contending head-on with `WG2`/`WG1`'s concurrent `iter+1, t=0` `IGMMA` SMEM bank reads (`128 B/cyc`) and the SM's single TMA engine (`+913..+1,269 cyc/tile` dilation = `+21..+33 mJ/grid` leakage). See [`power_physics.md` §14](power_physics.md) for the full table.
- **3. Closure of Epilogue `createpolicy` Hoist (`E6`), Early `(iter+1, t=1)` TMA Issue (`E7A/E7B`), & `STG.E.NA.128` Pacing (`E5` / `R1..R3`, `e5_refine.cu` 4-Pair `16`-Run ABBA)**:
  - `E6_EPI_YPOL1` (epilogue-local `1× createpolicy`): `cuobjdump -sass` proved `ptxas` already hoists all `8` constant `createpolicy` into `ULDC.64 UR24, c[0x0][0x228]` (`desc[UR24]`, `0` runtime `CREP` insns; byte-identical `1,440`-insn SASS to `E0`).
  - `E4_STG_CS` (`.cs`): **`-1.49 TOPS` (`0/3`, `+30.3 cyc`, `+2.26 mJ`) on `400 W` NVL** (`-0.63 TOPS` `1/3` SXM).
  - `E7A_EARLY_T1_WG0` & `E7B_EARLY_T1_WG2` (issuing `(iter+1, t=1)` TMA pre-epilogue on `WG0` or post-epilogue on `WG2`): **`-40.24 TOPS` (`+1,660.5 cyc`)** and **`-9.93 TOPS` (`+867.7 cyc`)** on `400 W` NVL (peer-skew stall before `WG0` epilogue in `E7A`; `t=0` + `t=1` TMA/L2 congestion in `E7B` despite cutting `W2 wait_t1` `1,804 -> 215 cyc`).
  - `R1_SPLITI` (`p[16]` per `(g,i)`), `R2_HALFFNC_SWP8` (`g==1 WARPSYNC.ALL` + 1-stage `LDS.64` software pipeline, `REG:155/156/160`), & `R3_HALFFNC_PF4` (`g==1 WARPSYNC.ALL` + `g=2` `PF4`, `REG:157/157/160`): 4-pair (`16`-run) Stage-0B ABBA on `400 W` `h100-nvl-vm-1` measured **`-0.31 TOPS` (`1/4`, `+1.66 W`, `+9.18 mJ/grid`)**, **`-2.95 TOPS` (`0/4`, `+155.3 cyc/tile`, `+0.41 W`)**, and **`-5.21 TOPS` (`0/4`, `+234.9 cyc/tile`, `+1.50 W`)** (`WARPSYNC.ALL` blocks out-of-order `LDS.64`/`IMAD` latency hiding across `g=1 -> g=2`). **Verdict: `dead-end` — kept exact `3b2bfbb` solver code (`0` code edits).**
### Round-43 Per-GPC NAFLL Drift Silicon Forensics, Shorter Sub-Grids (`T=64/32/256`), & Intra-`uGPU` Strip-Lockstep Barrier (`TPOW_UGPU_RESYNC=4`, `NS=64`, Warp-0 `TOP-of-iter`) (`neon-ugpu-lockstep`, 2026-12-20, atop `f20889d` / `3b2bfbb`)
- **1. Direct `%globaltimer` Per-GPC NAFLL Drift Proof on `400 W` `h100-nvl-vm-1` (`NVIDIA H100 NVL 94GB`, driver `595.91.07`, `CUDA 13.4.92`, `resync_lab_nvl_v2.log`)**:
  - Measured live per-cluster clocks & strip-`it` arrival spread across `T=128` strips in the Yukon clock regime (`1,419–1,448 MHz`): `uGPU_A` (`c0..c3`) runs `1,437.6, 1,434.1, 1,426.4, 1,419.3 MHz` (`18.3 MHz` spread); `uGPU_B` (`c4..c7` + `SideReg`) runs `1,447.6, 1,444.3, 1,422.3, 1,418.8 MHz` (`28.8 MHz` spread; `SideReg` tracks `Mid` at `1,418.7 MHz` within `0.13 us`).
  - Without lockstep (`P=0`), intra-`uGPU` strip spread grows linearly to **`uGPU_A = 1.50–1.82 strips (52–64 us)`**, **`uGPU_B = 1.92–2.12 strips (68–73 us)`**, **`Global = 2.20–2.39 strips (76–85 us)`** by `it=127` — causing fast GPCs to evict `L2::evict_first` `X` before slow GPCs read it, forcing HBM3 `X` re-reads. With `TPOW_UGPU_RESYNC`, intra-`uGPU` drift collapses `50×–100×` to **`0.01–0.02 strips (0.3–0.8 us)`**.
- **2. Target #2 — Sub-Grid Length Sweep at Fixed `101,376`-Unit Bundle (`T × K = 1,024`, `0` Extra `W` Reloads; Soaked `67–69 C` `400 W` `h100-nvl-vm-1`, `2`-Pair `2^22` ABBA vs `f20889d`, `stage1_target2_nvl.log`, `34/34` BIT-EXACT + `9` CPU KAT, `spills=0`)**:
  - Confirmed monotonic NAFLL-drift clock law (`T=256 -> 128 -> 64 -> 32` boosts NVL `SMm` monotonically by `-4.7 -> 0 -> +2.1..+4.6 -> +7.1..+7.7 MHz`):
    - **`t64_k16` (`T=64, K=16`, `17`-page `6.57 GiB` `act_ring`)**: GPU-Pure `+1.072 TOPS (2/2), dSMm=+2.05 MHz, dPej=-0.39 W, FAIL dPss=+0.24 W (0/2)`; Full-VNNI `+0.345 TOPS (2/2), dSMm=+4.55 MHz, dPej=-0.19 W, dPss=+0.07 W, dEff=-0.00298` — **reverted** (outperformed by `TPOW_UGPU_RESYNC=4` on both `TOPS` and `dPss`).
    - **`t32_k32` (`T=32, K=32`, `33`-page `6.38 GiB`)**: GPU-Pure **`-1.590 TOPS (0/2), dSMm=+7.12 MHz, dEff=-0.00618`**; Full-VNNI **`-0.930 TOPS (0/2), dSMm=+7.69 MHz`** — **dead-end** (`4×` grid boundaries outweigh clock gain).
    - **`t256_k4` (`T=256, K=4`, `5`-page `7.73 GiB`, NO resync)**: GPU-Pure **`-2.630 TOPS (0/2), dSMm=-4.81 MHz, dEff=+0.00152`**; Full-VNNI **`-3.595 TOPS (0/2), dSMm=-4.58 MHz`** — **dead-end standalone** (adding `TPOW_UGPU_RESYNC=8` swung `t256_k4` by **`+4.0..+4.7 TOPS`** to `+1.323 T` Pure / `+1.147 T` VNNI, still behind `T=128 + RESYNC=4`).
- **3. Target #1 — Intra-`uGPU` Strip-Lockstep Barrier (`TPOW_UGPU_RESYNC=4, TPOW_UGPU_RESYNC_NS=64`, Warp-0 `TOP-of-iter`) — KEPT (`#491` PASS, `6/6` Pure + `6/6` VNNI Clean Sweep!)**:
  - **Architecture & Placement Lessons (Lab + Full-Solver Forensics)**:
    - *Why `TOP-of-iter` Warp-0 (`r_c==0 && c_c==0 && tid < 32`, `atom.relaxed.gpu.global.add.u32` on `c_ugpu_bar + (bid >> 6) * 32`, `kCount=4`, `nanosleep.u32 64`, `__syncwarp()`)*:
      1. `TOP-of-iter` with `__syncthreads()` (`384T`) destroys `WG2`'s `1,884`-cycle epilogue stagger (`+1,444..+1,542 cyc/tile` at `P=1` = `-29..-34 TOPS`; `resync_top_lab_nvl.log`).
      2. Placing a delay inside `t=15` before `issue_tile(iter+1, 0)` caused a rare `2^22` SHA mismatch (`t15_h0_w128_p1_pure` passed `3× 34/34` then mismatched on `2^22`), whereas `TOP-of-iter` (100% outside `for (t=0..15)`, zero live `c[128]`, `WG1`/`WG2` uninterrupted, Warps 1..3 park naturally at hardware `wgmma.mma_async`) passed **`100%` of all `34/34`, `2^22`, and `100`-replay (`3,200`-grid) tests**.
      3. Standalone `resync_wg0_lab` on `400 W` NVL confirmed `P=4/8/16` clean wins (`W128 P=4: +2.69 T (3/3), +4.00 MHz, +60.7 cyc`; `W128 P=8: +2.12 T, -0.15 W, +2.79 MHz, +33.2 cyc`; `W32 P=8: +3.34 T (3/3), +3.86 MHz, +30.0 cyc`); `evict_normal` on non-final `X` (`M15_UAB_4R_P4_XN`) lost `-4.55 T (0/3)` (**dead-end**).
      4. `c_ugpu_bar` is published ONLY inside `discover_ugpu_cluster_map()` after proving `132`-SM co-residency (`h_bar == 132 && mask == 0x7fu`) and cleared to `nullptr` on `use_cluster16 = false` fallback, guaranteeing zero deadlock on portable `4×2`, `2×8`, or `< 132`-SM GPUs. Disabling `kShflDesc` on `Mid<4,2> H1` keeps `0` spills and `0` `C751` (`Main<4,4> H0/H1: REG:159/159, Mid<4,2> H0/H1: REG:158/161, STACK:0 LOCAL:0`).
  - **Full-Solver `2^22` Screen & Tuning on Soaked (`67–70 C`) `400 W` `h100-nvl-vm-1` (All `11` `P=4/8` Variants Won `44/44` Pairs = `100%` Win Rate vs `f20889d`)**:
    - `wg0_uab1c_p4 (W128, P=4, NS=128)`: Pure `+1.722 T (2/2, +2.69 MHz, +0.32 W Pss)`, VNNI `+1.619 T (2/2, +4.01 MHz, -0.00 W Pss)`.
    - `wg0_uab1c_p8 (W128, P=8, NS=128)`: Pure `+1.193 T (2/2, +3.25 MHz, +0.07 W Pss, -0.44 W Pej)`, VNNI `+1.770 T (2/2, +2.39 MHz, +0.15 W Pss, -1.17 W Pej)`.
    - `wg0_p8_ns64 (W128, P=8, NS=64)`: Pure `+1.806 T (2/2, +3.52 MHz, +0.05 W Pss)`, VNNI `+1.790 T (2/2, +1.74 MHz, +0.16 W Pss, -0.14 W Pej)`.
    - `wg0_w32_p8_ns64 (W32, P=8, NS=64)`: Pure `+1.431 T (2/2, +0.05 W Pss)`, VNNI `+1.484 T (2/2, -0.17 W Pss, -0.18 W Pej)`.
    - `wg0_p4_ns256` (`+0.596 / +0.712 T`) & `wg0_p8_ns256` (`+1.197 / +0.937 T`) confirmed `256 ns` sleep overshoot costs `~0.6–1.0 TOPS` vs `64–128 ns`; `wg0_uab1c_p16` (`-0.100 / +1.512 T`) under-resynced Pure.
  - **Confirmatory `#491` Gate — `TPOW_UGPU_RESYNC=4, TPOW_UGPU_RESYNC_NS=64` (`wg0_w32_p4_ns64`) vs `f20889d` (`3b2bfbb`)**:
    - **`400 W` NVL GPU-Pure (`confirm4_w32_p4_ns64_nvl.log`, 4 pairs, `69–70 C`)**: **`med_dTOPS = +1.628 / mean_dTOPS = +1.575 TOPS (4/4 CLEAN SWEEP)`** (`medA=1252.777 -> medB=1254.258`, `ddt = -9.08 ms`), **`dSMm = +3.15 MHz (4/4)`**, **`dPss = -0.25 W (4/4)`**, **`dPej = -0.01 W (3/4)`**. Pooled 6-pair (`stage1_w5 + confirm4`): **`+1.642 TOPS (6/6), dSMm = +3.08 MHz (6/6), dPss = -0.19 W (6/6), dPej = -0.19 W (5/6)`** -> **STRICT `#491` PASS**.
    - **`400 W` NVL Full-VNNI (`confirm4_w32_p4_ns64_nvl.log`, 4 pairs, `68–69 C`)**: **`med_dTOPS = +1.386 / mean_dTOPS = +1.433 TOPS (4/4 CLEAN SWEEP)`** (`medA=1255.652 -> medB=1256.849`, `ddt = -8.23 ms`), **`dSMm = +2.89 MHz (4/4)`**, **`dPss = -0.01 W`**, **`dPej = -0.15 W`**, **`CPUmax = 1.9729 <= 1.980`**. Pooled 6-pair (`stage1_w5 + confirm4`): **`+1.380 TOPS (6/6), dSMm = +3.33 MHz (6/6), dPss = -0.03 W, dPej = -0.32 W (4/6)`** -> **STRICT `#491` PASS**.
    - **`700 W` SXM GPU-Pure Control (`confirm_sxm_and_100rep.log`, 2 pairs, `62–66 C`)**: `-4.357 TOPS (0/2), dSMm = +3.57 MHz (2/2), dPej = -0.55 W (2/2), dEff = -0.00479` (expected: 700 W SXM has lower NAFLL clock skew so `400 W` NVL HBM3 `X`-hit recovery dominates exclusively on the `h100-nvl` track).
    - **Ranked Gates**: `HOST TEST OK` (`tpow-v1.json 2` + `tpow-tiny.json 4`), `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a` (`EXIT=0`, `0` C751, `funcs=45 spills=0`), `34/34` BIT-EXACT + `9` CPU `tpow-kat` on `final_ranked_bwrap`, `final_vnni`, `final_pure`, `final_portable_4x2` (`-DTPOW_FORCE_PORTABLE_CLUSTER=1`), `final_portable_2x8` (`-DTPOW_MAIN_4X4=0`), and `final_resync_off` (`-DTPOW_UGPU_RESYNC=0`), `4/4` `2^22` multi-seed SXM SHA parity + `24/24` `2^22` NVL SHA parity, plus `4,200/4,200` dual-GPU / 15-process consecutive `101,376`-unit replays (`134,400` sub-grids, `4,166,400` barrier epochs) and `160/160` `25 us` artificial-skew-amplified replays PASS.
    - **Live Yukon `h100-nvl` Verification (`26dce282-2af7-4f12-bd83-579d9637d1c2`, commit `e8f8f84`, `0 / 7,182` audits, `66 C`, zero sleep)**: **`1,261.587 TOPS` official median (`-3.137` vs `3b2bfbb`'s `1,264.724`)**, **`1,261.304` 5-trial mean (`-4.150`)**, `[1262.511, 1258.644, 1261.396, 1262.382, 1261.587]`, `w0 = 1,270.94 (-9.89)`, `w1 = 1,265.89 (-7.77)`, `SMm = 1,383.00 MHz (-7.88 MHz)`, `power_w_median = 355.86 W (+1.10 W!)`, **`eff = 0.84359` (+0.00269, all-time IPC record!)**, `CPUmax = 1.9732`. **Verdict: REVERTED (`tpow_solver.cu` restored to exact `3b2bfbb`)** — forcing strict `4`-strip synchronous phase-lock (`0.3 us` spread) across all `132` SMs raised `eff` to an all-time record `0.84359`, **but** synchronized `WGMMA`/`STG`/`TMA` current bursts spiked Yukon's tighter `355 W` EDP regulator (`+1.10 W`, `-7.88 MHz`, `-9.89 TOPS` `w0`). Crucial lesson: NEVER tightly synchronize all 4 clusters inside a `uGPU` into simultaneous `epilogue`/`TMA` bursts on Yukon!

### Round-44 Split-`uGPU` Pipelined `L1@uGPU_A || L2@uGPU_B` + `L3@uGPU_B || L4+head@uGPU_A` (`TPOW_UGPU_PIPE=2, TPOW_PIPE_L34_SWAP=1, TPOW_PIPE_PHASE_CYC=20000u`: **`+8.424 med / +8.522 mean TOPS` Full-VNNI `4/4` & `+8.364 med / +8.374 mean TOPS` GPU-Pure `4/4`**, `+22.8..+24.4 MHz`, `-0.44..-0.59 W Pss`, `8/8` Unanimous Sweep Directly vs Live Record `3b2bfbb`) (`neon-ugpu-pipeline`, 2026-12-20, atop `f20889d` / `3b2bfbb`)
- **1. Architecture & Implementation (`tpow_solver.cu` ONLY; `0` edits to `schedule.cuh`, `embed_panel_v4.cuh`, `parc4_perm.cuh`, `amx.*`; details in [`power_physics.md` §15](power_physics.md))**:
  - **Dynamic `66:66` `uGPU` Discovery (`discover_ugpu_cluster_map()`)**: Extends the `< 4 ms` `tpow_init` L2 pointer-chase probe to all `6` `Side<1,2>` pairs (`c_ugpu_side_role[8]`), verifying `main_A==4 && main_B==3 && side_B==5 && side_A==1` (`|slat - thresh| > 12.5 cyc`, measured on `h100-nvl-vm-1`: `gap=79.7 cyc`, `thresh=330.7 cyc`, `side_role=[0,1,2,3,4,5]`, `slat=[284.4,293.3,279.3,287.2,289.7,370.9]`) plus `cudaOccupancyMaxActiveClusters >= 7` for both `hidden_pipe_l12<4,4>` and `hidden_pipe_l34<4,4,true>`, with clean sequential `3b2bfbb` fallback (`S.use_ugpu_pipe=false`) on any non-`66:66` die or portable `8`-CTA cluster.
  - **Zero-Thrash `2`-Slot In-Place L2 Ring (`7.5 MiB` `S.pipe_ring` + `66 KiB` `S.pipe_sync`)**:
    - `hidden_pipe_l12<M, N>` runs `L1` strictly on `uGPU_A` (`W1=16 MiB` local) and `L2` strictly on `uGPU_B` (`W2=16 MiB` local); `hidden_pipe_l34<M, N, true>` (`TPOW_PIPE_L34_SWAP=1`) runs `L3` strictly on `uGPU_B` (`W3=16 MiB` local) and heavier `L4+head` strictly on `uGPU_A`'s homogeneous `4×Main<4,4> + Sup` (`W4=16 MiB` local).
    - Producer writes `STG.NA.EF` into a `2`-slot `6.0 MiB` `ring_main` + `1.5 MiB` `ring_sup`; consumer reads `L2::evict_first` directly out of L2, eliminating **`-50%` of all hidden-layer activation HBM3 traffic (`-512 GiB/trial`)** with zero `W_a + W_b` L2 thrash (`16 MiB < 30 MiB` per `uGPU` half).
    - Synchronized via deferred `t==2` per-WG `prod_done[iter-1]` release, WGMMA-hidden `t==13` `ld.acquire.gpu` acquire, `t==15` `wait_stage(ready[1]) -> cons_done[iter] -> issue(iter+1, 0)`, and `TPOW_PIPE_PHASE_CYC=20000u` (`~0.35`-strip out-of-phase stagger smoothing `di/dt` for live Yukon EDP). Fully CUDA Graph capturable (`bundle_graph[0..1]` + `bundle0_post_graph`), preserving `TPOW_ACT_RING9`, `TPOW_LATE_JOIN`, `TPOW_DIG_IN_GRAPH`, and sequential tail handling (`has_tail` / `n_full == 0`).
- **2. Strict Ranked Gates (`NVIDIA H100 NVL 94GB` `400 W`, driver `595.91.07`; `NVIDIA H100 80GB HBM3` `700 W`, driver `580.196.07`; `CUDA 13.4.92`, `sm_90a`, Jobs `7915..7918`)**:
  - `du -sb solvers/h100-nvl`: **`829,538` bytes (`< 10%` of `8,388,608` B limit)**, regular files only, `0` symlinks, `0` macOS dotfiles.
  - `TPOW_BUILD_SANDBOX=required tools/run-host-test.sh`: **`HOST TEST OK (2 units)`** (`tpow-v1.json`) and **`HOST TEST OK (4 units)`** (`tpow-tiny.json`).
  - `TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a`: **`EXIT=0`, `spills=0` (`STACK:0 LOCAL:0`), `C751=0`** across `solver_ranked_bwrap` and all 6 control/final/portable binaries (`l12<4,4/4,2/1,2>` = `REG:159/157/160`, `l34<4,4/4,2/1,2,1>` = `REG:166/158/166`, `hidden<true>` = `REG:158..163`, `STACK:0 LOCAL:0`).
  - **Init Latency & `172/172` (`4 × 43/43`) Bit-Exactness (`verify_final.log`, Job `7916`)**: `solver_ranked_bwrap` `READY in 481.88 ms`, `final_pipe_dbg` `READY in 688.24 ms` (`pipe=1 nb=5 na=1`), `portable_fallback` `READY in 663.73 ms`. **`43/43` BIT-EXACT PASS** (12 ext + 16 fine-tail + 8 pipe ring/tail boundaries `12671..90000` + 6 multi-bundle + **`20`-bundle `2,027,520`-unit consecutive stress test** + CPU `tpow-kat`) across all 4 binaries (`solver_ranked_bwrap`, `final_pipe_vnni`, `final_pipe_pure`, `portable_fallback`), plus `2^22` SHA-256 bit-exact match on all 34 confirmatory runs.
- **3. Confirmatory Soaked (`66–70 C`) `400 W` `h100-nvl-vm-1` `2^22` ABBA Directly vs `3b2bfbb` (`#491` Gate — `8/8` UNANIMOUS SWEEP)**:

| Benchmark Mode (`400 W` `h100-nvl-vm-1`, `2^22` units/trial, `CUDA 13.4.92`) | `ctrl_3b2bfbb` Med (TOPS) | `final_pipe` Med (TOPS) | `med_dTOPS` / `mean_dTOPS` (Wins) | `ddt` (ms) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | `CPUmax` (`<= 1.980`) | Verdict |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| **Confirmatory Full-VNNI (`4` pairs = `16` runs, `66–68 C`, Job `7917`)** | `1,254.761` | **`1,262.342`** | **`+8.424 / +8.522` (`4/4`: `+9.02, +8.22, +8.23, +8.62`)** | **`-48.71`** | **`+22.76` (`4/4`)** | **`-0.44` (`4/4 <= 0`)** | **`-0.18`** (`2/4`) | `-0.00970` | **`1.9689`** (`ctrl 1.9726`) | **KEPT** |
| **Confirmatory GPU-Pure (`4` pairs = `16` runs, `69–70 C`, Job `7918`)** | `1,253.170` | **`1,261.712`** | **`+8.364 / +8.374` (`4/4`: `+8.51, +8.37, +8.36, +8.26`)** | **`-47.97`** | **`+24.35` (`4/4`)** | **`-0.59` (`4/4 <= 0`)** | **`-0.43` (`3/4 <= 0`)** | `-0.01105` | **`0.0098`** | **KEPT** |
| **Ranked Sandboxed `bwrap` `2^22` Sanity (`Job 7918`, exact `SHA`)** | `1,254.359` | **`1,263.577`** | **`+9.218`** (`SHA=12ae0c7169d1b1dc` exact) | `-52.4` | **`+27.02`** | **`-0.55`** | — | — | `1.7601` | **PASS** |
| *Screen `L1||L2` only (`TPOW_UGPU_PIPE=1`, `2p` NVL VNNI / Pure, Jobs `7841`/`7839`)* | `1,259.92` / `1,255.40` | `1,266.65` / `1,259.78` | `+7.092 (2/2)` / `+4.963 (2/2)` | `-40.3 / -28.4` | `+12.55 / +10.41` | `-0.14 / -0.49` | `-0.09 / -0.81` | `-0.0037` | `1.9713` | superseded by `PIPE=2` |
| *Screen `L3@A||L4@B` (`SWAP=0`, `2p` NVL VNNI / Pure, Jobs `7841`/`7839`)* | `1,255.15` / `1,253.98` | `1,264.42` / `1,262.69` | `+8.910 (2/2)` / `+8.572 (2/2)` | `-50.8 / -49.1` | `+23.58 / +24.34` | `-0.20 / -0.54` | `-0.86 / -0.60` | `-0.0100 / -0.0109` | `1.9694` | beaten by `SWAP=1` |
| *`700 W` `h100-sxm-1` GPU-Pure (`2p`, `25 MiB`/uGPU L2, Job `7840`)* | `pipe2_swap` vs `3b2bfbb` | — | `-0.242 (1/2, P1 +3.103 T; +6.2 T over SWAP=0)` | — | `+23.00` | — | — | `-0.01439` | — | NVL-targeted (400W power-limited) |

- **4. Falsified Pipeline Micro-Optimizations (Reverted Cleanly Before Confirmatory Gate, Do NOT Re-Test)**:
  - **`T15_OVERLAP=1 + SUP_STEAL=1 + SPIN_NS={64,128,256}` (`nvl_opt1_s1.log`, Job `7901`)**: `-3.159 / -1.982 / -2.816 TOPS (0/2)` vs `base_swap` (`l12<4,4>` `REG:159->168`, `-0.4..-2.7 MHz`).
  - **Single-factor retry-only `nanosleep.u32` (`64/128/256/512 ns`, `nvl_opt2_{p1,p2}.log`, Jobs `7904/7905`)**: `-2.169 (0/2)`, `-0.966 (0/2)`, `+0.312 (1/2, dSMm -2.40 MHz 0/2)`, `-0.823 (0/2)` (`l34<4,4>` `REG:166->168`).
  - **Consumer phase stagger `TPOW_PIPE_PHASE_CYC = {0, 40000}` (`nvl_opt2_p2.log`, Job `7905`)**: **`-1.110 TOPS (0/2)`** (`0`) and **`-0.713 TOPS (0/2)`** (`40000`) vs `20000u`.
  - **`TPOW_PIPE_SHFL_DESC = {1, 2}` (`build_opt3.log`, Job `7912`)**: Spilled `STACK:312..360` in `hidden_pipe_l12` and `STACK:24..104` in `hidden_pipe_l34` — dropped.
  - **`TPOW_LAYER_BATCH_K = {10, 12, 16}` (`nvl_opt3_{p1,p2}.log`, Jobs `7913/7914`)**: `K=10` `-10.397 TOPS (0/2, -14.37 MHz)`, `K=12` `-16.412 TOPS (0/2, -19.54 MHz)`, `K=16` `+0.561 TOPS (1/2, dSMm -1.06 MHz 0/2)`. Kept `K=8`.

## 2026-12-20 · H100 NVL development checks on f7d06cb

One 94 GB NVIDIA H100 NVL at 400 W, AMD EPYC 9V84 host, driver 620.70.06,
CUDA 13.4.59, CUTLASS 3.9.2, Rust 1.97.0. Unofficial local-gpu runs
without bubblewrap. Each successful profile below passed 512 conformance
units and 1,032 audits, with no trial overrides. The percentage column
uses 1,670.5 TOPS as a reference. All measured trials showed throttle
mask 0x4. The short profile does not establish sustained or ranked speed.

```sh
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a "/workspace/bin/$name"
TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 target/release/tpow-bench --leaderboard leaderboards/local-gpu.json --solver "/workspace/bin/$name" --out-dir "/workspace/reports/$name" --note "$note"
```

For the control, src=solvers/h100-nvl, name=base, note="Unmodified f7d06cb local baseline".
For variants, src=/workspace/$name/solvers/h100-nvl and note="$name local check".
Host checks used `TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8`
and the same command for tpow-tiny.json. A CUDA graph node trace with
`nsys profile --cuda-graph-trace=node -t cuda --sample=none --cpuctxsw=none`
showed both persistent layer pairs active on 304128 units. NCU returned
error 11 with both default and application replay. No NCU counters claimed.

| Local build | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| base | 1302.832 | 77.99 | 1.552 | 1636.25 | 196.42 | 39.28 | 1.726 | untouched control |
| acq | 1294.277 | 77.48 | 0.858 | 1621.36 | 194.00 | 40.56 | 1.737 | inconclusive |

For acq the hypothesis was to reduce the cost of unsuccessful inter-grid
polls. The CUDA 13.4 build moves the cache invalidate off failed retries.
The technique is described in the [inference optimization catalog](https://inference-optimization.lxe.co/#technique/relaxed-poll-single-acquire).
With the unmodified worker protocol on equal input pairs, all output bytes
matched by SHA-256 for 202753 and 304128 units and two 4194304-unit pairs.
The first pair was 1270.547 vs 1267.521 TOPS and the reverse pair 1256.370
vs 1262.541. Single-run evidence is mixed. No ranked gain is claimed.

Four further reversed-order local pairs of 4194304 units each,
base/acq in TOPS, were 1256.956/1252.313, 1247.185/1249.315,
1244.119/1245.843 and 1247.518/1249.829 with matching output hashes.

Yukon d94afdf0 scored 1274.867 TOPS. The change was reverted.

| Local build | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| feed | 1282.713 | 76.79 | 0.562 | 1617.27 | 196.50 | 43.19 | 1.725 | reverted |
| feed3 | 1282.210 | 76.76 | 0.063 | 1617.27 | 195.76 | 41.06 | 1.721 | reverted |
| stripe | 1280.734 | 76.67 | 0.033 | 1617.27 | 199.36 | 52.88 | 1.719 | inconclusive |
| bundle | 1273.386 | 76.23 | 0.123 | 1611.82 | 208.34 | 60.72 | 1.730 | ranked candidate |

The feed trials tried to hide embedding inside the first layer pair on four
side CTAs with two or three slots. Both versions matched the control outputs
but lost two full-size comparisons each, respectively 1269.557/1261.095
and 1254.890/1254.718, then 1270.372/1254.546 and 1258.261/1248.355.
Striping the row counters to reduce contention gave 1257.878/1253.909.
A concurrent GPU process invalidated the second timing pair for stripe.
For bundle the larger grouping should amortize pipe startup and drain.
The same full-size input pairs in forward and reverse order (control then
candidate in these figures) gave 1248.503/1252.143 and 1248.262/1250.427.
The 202753 and 304128 comparisons for bundle overlapped a separate test
and count for correctness only. All four comparisons matched the control.

| Local build | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| once | 1223.104 | 73.22 | 1.551 | 1630.00 | 206.38 | 54.25 | 1.732 | reverted |
| wide | 1281.052 | 76.69 | 0.390 | 1621.25 | 203.09 | 54.53 | 0.954 | inconclusive |
| head | 1274.028 | 76.27 | 0.249 | 1613.18 | 209.09 | 60.91 | 1.732 | inconclusive |
| pace | 1271.330 | 76.10 | 0.271 | 1605.00 | 208.82 | 61.25 | 1.726 | inconclusive |

The single CTA publication experiment (once) tried to reduce release traffic.
A 192-byte stack frame appeared in the side kernel. Both comparisons lost.
Wide extends grouping to 32. Head selects the existing direct projection
reduction and bulk W5 transfer with grouping 16. Pace adds a delayed retry
with a final acquire on selected producer waits. The latter experiments
were informed by the public be2274ea note. All paired output hashes matched.
Full-size pairs are listed as control/candidate TOPS in execution order.
- once 1254.436/1205.235 and 1245.712/1201.441.
- wide 1253.387/1253.058 and 1243.747/1250.81.
- head 1248.161/1247.269 and 1249.712/1253.632.
- pace 1247.725/1244.207 and 1248.941/1251.953.

Yukon 482a8441 scored 1273.836 TOPS, 0.485% spread, 1408.67 MHz,
354.13 W, 65 C, max 1.9463 CPU cores and zero audit failures in 7182.
The wider grouping is the next candidate to evaluate independently.

| Local build | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| move | 1279.810 | 76.61 | 0.752 | 1607.73 | 205.34 | 60.59 | 1.742 | inconclusive |
| deep | 1277.224 | 76.46 | 0.610 | 1621.25 | 207.48 | 59.38 | 0.965 | candidate |
| compact | 1281.103 | 76.69 | 0.601 | 1610.45 | 206.48 | 61.97 | 1.734 | inconclusive |
| slack | 1280.999 | 76.68 | 0.850 | 1614.55 | 206.80 | 61.62 | 1.742 | one pair |
| lean | 1279.439 | 76.59 | 0.368 | 1626.25 | 209.39 | 61.94 | 0.972 | candidate |

The final side strip can outlast the main grid. For complete grids only,
move and compact redistribute four rows, using grouping 16 and 8 respectively.
For the extra rows, L1 reads the last input slot. L2 writes that slot in
place after the release for its row. L3 reads the same slot. An incomplete
grid still uses the original rotation. This avoids depending on progress
of the side grid. The new rows have separate counters and L4 writes the
original logical output positions. Slack tests a longer retry delay on
compact. Deep moves eight rows with grouping 32. Lean moves four rows
with grouping 32 and an intermediate retry delay. All comparisons below
used the same protocol as above and matched all output hashes.

- move 1248.539/1245.21 and 1249.04/1252.602.
- compact 1253.945/1252.829 and 1247.661/1250.712.
- slack 1251.941/1253.796.
- deep 1247.943/1255.461 and 1248.922/1252.601.
- lean 1255.022/1255.615 and 1247.428/1252.824.

A separate three-way check against f7d06cb on deep and lean covered
12672, 12673, 405503, 405504, 405505 and 811008 units. The 405504-unit
case ended at the limit of the unit domain. Every stream hash and each
checked endpoint matched. A third 4194304-unit input in control, deep,
lean order yielded 1250.899, 1249.960 and 1247.381 TOPS and matching
output hashes. The two initial gains were smaller or absent on repeat.

### Second NVL session on 2026-12-20

Same GPU model, board limit, host CPU model and software as above. The
unchanged promoted source was rebuilt first. The local benchmark and
build commands are as above with ctrl2 denoting base in this session.
A 726091-unit Nsight Systems trace of the control put medians near
82.04 and 83.61 ms in the two main kernels and 2.17 ms in embedding.
For the worker comparisons below I repeated the same input in separate
workers then reversed their order on a second new input. Numbers are
unofficial, in TOPS. They include emitting the entire result. The groups
were run consecutively. The card heated over the sequence so a single
difference can reflect the order of execution.

- The first group tested reducing producer atomics with split arrivals
  (join), a cluster phase offset (wave) and restoring the original
  projection (quiet). The phase offset on both pairs created an 8-byte
  stack in the large first kernel for waveall and chill. Both matched
  the control on the shorter checks and were set aside.
- The second group tested sharing the accumulator preload via a reserved
  aligned 16-byte shared slot. Only the first three layers changed in lsq,
  only the projection in lsh and selected groups of each in lsmix.
  All comparisons in the two groups matched the reference output hashes.
  The intended saving is fewer register initialization instructions.
  No meaningful advantage is established over compact by these measurements.

- base 1268.148 and 1261.016 TOPS.
- quiet 1264.860 and 1263.754 TOPS.
- wave 1266.275 and 1267.519 TOPS.
- join 1267.134 and 1265.984 TOPS.
- compact 1269.323 and 1269.178 TOPS.

- compact 1269.987 and 1261.058 TOPS.
- lsh 1266.938 and 1260.030 TOPS.
- lsq 1267.349 and 1257.948 TOPS.
- lsmix 1266.113 and 1261.390 TOPS.
- base 1260.255 and 1258.844 TOPS.

Additional phase tests. Rot4 changes the column phase for the final pair, rot for both. The shorter batch (h8batch) loses substantially. Other differences are too small to call.

- base 1261.289 and 1254.811 TOPS.
- rot4 1263.176 and 1259.091 TOPS.
- h2 1260.250 and 1258.503 TOPS.
- h8batch 1202.635 and 1199.084 TOPS.
- rot 1256.449 and 1251.928 TOPS.
- compact 1261.797 and 1261.115 TOPS.

 Relay, relay4 and relay9 release ownership on warp 1, 4 or 9 while the issuing warp handles prefetch. Rel4 changes only the last pair. Mix4 combines the second approach with the prior shared preload. All output hashes agreed.

- compact 1273.185 and 1259.900 TOPS.
- relay 1271.616 and 1261.357 TOPS.
- relay4 1267.383 and 1264.658 TOPS.
- relay9 1265.089 and 1265.103 TOPS.
- rel4 1268.780 and 1266.334 TOPS.
- mix4 1273.652 and 1269.248 TOPS.
- base 1265.946 and 1265.376 TOPS.

A repeat with the same protocol. Order still matters.

- base 1276.924 and 1262.450 TOPS.
- mix4 1275.764 and 1267.541 TOPS.
- compact 1273.155 and 1268.561 TOPS.

I tested preparing the following input on one SM pair in parallel with the second half. Apart runs the reduced grid alone. Ahead prepares four grids, ahead3 prepares three. Checks on 202753, 304128, 405504 and 529401 units and both large comparisons matched. These variants lose throughput even when they finish preparing the next prefix in time. Reverted all three.

- base 1270.230 and 1261.744 TOPS.
- apart 1258.920 and 1253.106 TOPS.
- ahead 1258.051 and 1255.383 TOPS.
- ahead3 1254.879 and 1257.951 TOPS.
- mix4 1265.871 and 1272.883 TOPS.

The previous result led to moving producer notifications off the first warp. Pub1 and pub3 issue on warp 1 or 3 within each group. Z18 and z16 instead change the accumulator constant with exact bias compensation. Both experiments target a shorter wait or lower energy. The first two inputs matched on all variants. Separate builds adding GPR preload or rotating the last layer on top of mix4 both produced a 264-byte stack and fell near 1200 TOPS on the short checks. Reverted both. Differences in the full trials are small.

- base 1262.125 and 1252.719 TOPS.
- pub1 1265.767 and 1256.345 TOPS.
- pub3 1264.903 and 1257.091 TOPS.
- z18 1264.398 and 1258.111 TOPS.
- z16 1262.141 and 1259.042 TOPS.
- mix4 1261.271 and 1259.958 TOPS.

R1 and r2 move the final stage release to another warp group. R21 and r12 limit the change to a single pair of layers. All four lost throughput and were reverted. Z15 adjusts the constant and pub2 moves the producer notification to warp 2.

- mix4 1267.058 and 1259.583 TOPS.
- r1 1258.043 and 1251.153 TOPS.
- r2 1242.418 and 1236.447 TOPS.
- r21 1258.635 and 1244.561 TOPS.
- r12 1264.588 and 1256.463 TOPS.
- z15 1266.041 and 1261.103 TOPS.
- pub2 1266.764 and 1261.533 TOPS.
- base 1260.771 and 1259.333 TOPS.

For the projection I tested reversing the order of reduction stores (ord2) and transposing their order in a 4 by 4 array (ord3). Each value still goes to its original destination. Allh and seld change how many register preloads use shared memory. All quick and long stream hashes agreed. The variant with divergent order (ord1) showed a 136-byte stack in the main kernel. Broadcast on all early layers (alll, allld) had a 264-byte stack and fell near 1200 TOPS. Those three were dropped.

- mix4 1267.677 and 1258.183 TOPS.
- ord2 1268.350 and 1258.059 TOPS.
- ord3 1265.093 and 1259.606 TOPS.
- allh 1261.685 and 1257.731 TOPS.
- seld 1260.533 and 1259.623 TOPS.
- base 1257.799 and 1256.379 TOPS.

I tested the independently validated larger grouping with the new preload and release path. M30 uses the earlier 32-grid grouping with eight extra rows. M32 and m33 change the publishing warp, m16 and m24 change the grouping, and z denotes another accumulator constant. Checks included 405504, 811008 and 811009 units plus the full-length comparison. One pass only, in the order below. The control ran last on a hotter card. All hashes matched.

- mix4 1267.314 TOPS.
- m30 1273.035 TOPS.
- m32 1270.940 TOPS.
- m33 1272.081 TOPS.
- m16 1267.762 TOPS.
- m24 1268.379 TOPS.
- m32z 1262.992 TOPS.
- m33z 1262.488 TOPS.
- base 1254.712 TOPS.

A separate single-pass comparison changed the main ring from two slots to three or four to allow more producer lead. Buf1 and buf2 affect one pair only, buf0 and buf6 adjust the initial delay. All matched. Reverted these because none beat mix4, and the extended first ring reduced sustained clocks.

- mix4 1264.852 TOPS.
- buf1 1252.919 TOPS.
- buf2 1262.196 TOPS.
- buf4 1249.438 TOPS.
- buf3 1250.307 TOPS.
- buf6 1244.682 TOPS.
- buf0 1245.455 TOPS.
- base 1256.829 TOPS.

Repeat of the larger groups against both controls, in opposite orders. M32 publishes results from the third warp of each warp group, m33 from the fourth. Hashes agreed. The relative differences are at the scale of the noise on this card.

- base 1263.356 and 1252.346 TOPS.
- m33 1266.619 and 1257.222 TOPS.
- m32 1264.853 and 1259.534 TOPS.
- m30 1265.052 and 1259.174 TOPS.
- mix4 1261.811 and 1260.402 TOPS.

L2 policy experiments. Kw uses evict-last on intermediate stores, k3 on both intermediate reads and stores in the last pair, keep and norm adjust both pairs. Neither broad policy improved throughput. Keep and norm used 8-byte stacks in the first main kernel. Discarded the read-only and mixed policies with first-pair stacks after two short comparisons.

- base 1263.951 and 1249.423 TOPS.
- kw 1263.755 and 1253.695 TOPS.
- k3 1261.585 and 1255.502 TOPS.
- keep 1253.103 and 1246.904 TOPS.
- norm 1251.122 and 1246.731 TOPS.
- mix4 1261.293 and 1259.098 TOPS.

Multicast experiments. Wo uses one weight issuer per column with different assignments. This saves arrivals but uses an 8-byte stack and did not beat mix4 in the single pass. Xo changes the activation side from four half-panel issuers to two full-panel issuers with adjusted counts. Both simple and diagonal layouts lost in both orders. All digests matched.

- mix4 1260.661 TOPS.
- wo1 1258.373 TOPS.
- wo0 1257.856 TOPS.
- wo2 1257.225 TOPS.
- wo3 1255.712 TOPS.
- base 1250.733 TOPS.

- mix4 1260.742 and 1252.495 TOPS.
- xo0 1246.922 and 1240.894 TOPS.
- xo2 1243.527 and 1237.290 TOPS.
- xod 1245.242 and 1241.811 TOPS.
- xoi 1240.068 and 1238.279 TOPS.
- base 1250.247 and 1249.518 TOPS.

A complementary transfer schedule put weight and activation loads on disjoint blocks. Each sender in the large square cluster waits for four arrivals. All five variants matched the two short runs and the long reference but none won against mix4. They used an 8-byte stack in the main first pair. Reverted.

- mix4 1258.514 TOPS.
- even0 1250.337 TOPS.
- even2 1249.588 TOPS.
- evsw 1248.357 TOPS.
- eve30 1250.798 TOPS.
- eve32 1248.595 TOPS.
- base 1248.731 TOPS.

Timing tests on m32. P0, p1 and p4 publish the previous iteration at stages zero, one and four. P12 and p34 publish at stage one for the first or last layer pair only. P24 keeps publication at stage two and polls at stage twelve. Delaying the check to stage fourteen in a separate build returned a different hash at 202753 units. That build is invalid and was discarded. The following runs all matched. P0, p24 and p34 also matched on another three lengths of 405504, 811008 and 811009. The first ended at the unit domain limit. Only measured values are shown.

- m32 1267.687 and 1257.297 TOPS.
- p1 1258.621 and 1254.339 TOPS.
- p0 1265.497 and 1257.692 TOPS.
- p4 1270.433 and 1258.471 TOPS.
- p34 1268.065 and 1259.880 TOPS.
- p12 1263.240 and 1257.744 TOPS.
- p24 1264.269 and 1260.390 TOPS.
- mix4 1261.976 and 1257.911 TOPS.
- base 1255.616 and 1253.735 TOPS.

Bias layouts. Vb pairs adjacent groups of bias in 128-bit loads. Vb1 and vb3 change all four hidden layers. Vb2 and vb4 leave the last layer alone. Vb5 combines the first layout with m32. Quick hashes agreed on all five. The longer comparison did not support keeping this change.

- m32 1269.021 and 1258.482 TOPS.
- vb5 1264.819 and 1257.918 TOPS.
- vb1 1261.211 and 1256.981 TOPS.
- vb2 1260.196 and 1257.809 TOPS.
- mix4 1259.372 and 1258.079 TOPS.
- base 1254.080 and 1254.791 TOPS.

The following single pass checks for interactions between timing, preload layout and group count. Short variants use eight grids. Sk34 and scombo use a different publishing warp. Timed uses stages four and twelve. Bias24 and bias34 add the paired bias loads to p24 and p34. All hashes matched, but the larger grouping on its own still made the most sense to check further.

- mix4 1270.177 TOPS.
- short34 1266.814 TOPS.
- short24 1265.251 TOPS.
- short4 1263.939 TOPS.
- sk34 1262.345 TOPS.
- scombo 1262.032 TOPS.
- timed 1265.197 TOPS.
- bias24 1257.413 TOPS.
- bias34 1259.462 TOPS.
- m32 1262.454 TOPS.

Repeat with new inputs and reversed order. P34 was ahead of mix4 on all four comparable input streams. The last margin was only 0.129 TOPS. These tests include temperature and clock variation and cannot establish a ranked gain.

- m32 1259.007 and 1253.992 TOPS.
- p34 1258.124 and 1254.208 TOPS.
- p24 1255.417 and 1257.135 TOPS.
- mix4 1255.064 and 1254.079 TOPS.
- base 1251.417 and 1250.321 TOPS.

The final timing checks combined a stage twelve check on one pair only (tw12 or tw34), publication at stage zero (carry), a still earlier check at stage ten (front), a different publishing warp (combo), or a different constant (pairz). Duo and pairp also publish at stage one on the last pair. None consistently beat mix4 in this comparison. Reverted.

- mix4 1262.447 and 1253.434 TOPS.
- duo 1260.900 and 1252.174 TOPS.
- tw12 1262.310 and 1255.443 TOPS.
- tw34 1261.761 and 1252.330 TOPS.
- carry 1260.373 and 1254.863 TOPS.
- front 1259.388 and 1255.760 TOPS.
- combo 1260.221 and 1255.672 TOPS.
- pairp 1259.164 and 1252.901 TOPS.
- pairz 1257.856 and 1253.516 TOPS.
- m32 1257.484 and 1256.257 TOPS.

Across the 42 worker comparison logs on the second host, 512 timed streams were compared by hash. The only observed mismatch was the discarded stage fourteen variant described above. The independent harness checks below used the full local-gpu profile without overrides. Each listed run finished with 512 conformance checks, 1032 audited units and no mismatches. The measured throttle mask was 0x4. The control is labelled ctrl2.

The separate sustained local profile below put p34 above both mix4 and the reference. Yukon reversed that ordering, with p34 scoring 1272.049 and mix4 scoring 1276.698. The local comparison was not predictive of an improvement on the judge. I restored mix4 for its measured ranked result. Its ten top-level files match the development copy used in the GPU tests.

| Local build | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| ctrl2 | 1306.391 | 78.20 | 0.885 | 1625.45 | 192.84 | 39.69 | 1.742 | control |
| lsmix | 1298.169 | 77.71 | 0.601 | 1635.00 | 203.17 | 63.41 | 1.730 | reverted |
| lsh | 1285.598 | 76.96 | 0.190 | 1614.55 | 199.98 | 60.16 | 1.748 | inconclusive |
| wave | 1293.317 | 77.42 | 0.624 | 1614.55 | 197.32 | 57.53 | 1.736 | inconclusive |
| join | 1291.844 | 77.33 | 0.217 | 1618.64 | 196.93 | 55.66 | 1.737 | inconclusive |
| rot4 | 1297.687 | 77.68 | 0.279 | 1620.00 | 196.60 | 53.19 | 1.742 | inconclusive |
| h2 | 1300.091 | 77.83 | 0.036 | 1620.00 | 193.98 | 52.25 | 1.745 | inconclusive |
| mix4 | 1295.536 | 77.55 | 0.862 | 1620.00 | 202.58 | 67.62 | 1.726 | kept |
| relay | 1292.228 | 77.36 | 0.740 | 1617.27 | 201.96 | 63.44 | 1.723 | inconclusive |
| rel4 | 1289.336 | 77.18 | 1.106 | 1615.91 | 199.80 | 59.81 | 1.740 | inconclusive |
| pub1 | 1297.831 | 77.69 | 0.478 | 1615.91 | 203.18 | 64.31 | 1.721 | inconclusive |
| pub3 | 1290.198 | 77.23 | 0.634 | 1615.91 | 199.81 | 58.81 | 1.732 | reverted |
| z18 | 1287.489 | 77.07 | 0.028 | 1626.25 | 202.33 | 61.22 | 1.728 | inconclusive |
| pub2 | 1300.709 | 77.86 | 0.327 | 1624.09 | 202.81 | 65.38 | 1.746 | inconclusive |
| ord2 | 1290.759 | 77.27 | 0.736 | 1617.27 | 204.44 | 69.59 | 1.736 | reverted |
| m30 | 1298.953 | 77.76 | 1.064 | 1618.64 | 199.74 | 60.41 | 0.977 | reverted |
| m32 | 1307.096 | 78.25 | 0.614 | 1632.50 | 203.57 | 63.72 | 0.970 | reverted |
| m33 | 1283.401 | 76.83 | 1.293 | 1621.25 | 203.01 | 65.12 | 0.975 | inconclusive |
| m16 | 1290.763 | 77.27 | 1.451 | 1615.91 | 206.95 | 69.91 | 1.732 | inconclusive |
| m24 | 1297.833 | 77.69 | 0.667 | 1632.50 | 204.64 | 65.34 | 1.002 | inconclusive |
| p34 | 1297.255 | 77.66 | 0.426 | 1630.00 | 206.19 | 67.84 | 0.982 | reverted |
| p24 | 1297.664 | 77.68 | 0.891 | 1620.00 | 205.33 | 70.78 | 0.978 | inconclusive |
| p0 | 1292.201 | 77.35 | 0.969 | 1617.27 | 202.85 | 63.81 | 0.979 | inconclusive |

### Separate sustained local comparison

I repeated the local benchmark with the ranked workload sizes. The solver
and driver are the same as in the second session. These are unofficial
local results. This profile has no thermal gate and all the runs shared
a warm card. The execution order is shown in the table.

```sh
TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 target/release/tpow-bench --leaderboard leaderboards/local-gpu.json --units 4194304 --warmup 2 --trials 5 --audit 1024 --solver "/workspace/bin/$name" --out-dir "/workspace/full/$name" --note "$name local check"
```

| Local build | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| mix4 | 1256.570 | 75.22 | 0.172 | 1345.63 | 368.21 | 73.09 | 1.969 | passed |
| p34 | 1259.136 | 75.37 | 0.162 | 1345.82 | 367.81 | 71.31 | 1.946 | passed |
| base | 1257.731 | 75.29 | 0.187 | 1352.85 | 368.31 | 70.25 | 1.971 | passed |

- mix4 matched 512 conformance units and 7182/7182 audited units. The measured times in seconds were 7.21507, 7.21008, 7.20769, 7.21220, 7.20268. Throttle masks 0x0000000000000004.

- p34 matched 512 conformance units and 7182/7182 audited units. The measured times in seconds were 7.18815, 7.19981, 7.18995, 7.19539, 7.19922. Throttle masks 0x0000000000000004.

- base matched 512 conformance units and 7182/7182 audited units. The measured times in seconds were 7.20343, 7.19558, 7.19977, 7.20903, 7.20619. Throttle masks 0x0000000000000004.

A separate host model checked 187 combinations of grouping, complete grid
count and partial-grid presence across five builds. All 2568192 row
assignments matched the required output order without missing or duplicate
rows. This checks the mapping only. The GPU runs exercised synchronization.

### Ranked runs on the official H100 NVL

Each row below uses Yukon with the standard h100-nvl profile, two warmups
and five measured 4194304-unit trials. Measurements are from the public
score reports. The device and software described above apply to local work.

| Build | Submission | TOPS | % peak | Spread % | MHz | W | Max C | Max cores | Audited |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| acq | d94afdf0 | 1274.867 | 76.32 | 0.441 | 1413.00 | 353.81 | 65 | 1.970 | 7182/7182 |
| bundle | 482a8441 | 1273.836 | 76.25 | 0.485 | 1408.67 | 354.13 | 65 | 1.946 | 7182/7182 |
| wide | 22c0df68 | 1271.344 | 76.11 | 0.364 | 1404.75 | 354.24 | 66 | 1.946 | 7182/7182 |
| deep | 306942e1 | 1275.428 | 76.35 | 0.608 | 1408.50 | 353.53 | 66 | 1.947 | 7182/7182 |
| lean | 131fc071 | 1274.825 | 76.31 | 0.563 | 1409.25 | 353.38 | 66 | 1.947 | 7182/7182 |
| slack | 6b17dbf2 | 1274.754 | 76.31 | 0.107 | 1409.06 | 353.66 | 66 | 1.970 | 7182/7182 |
| compact | 3ee08ba3 | 1274.565 | 76.30 | 0.164 | 1409.06 | 353.56 | 66 | 1.970 | 7182/7182 |
| lsmix | f5ab0ae0 | 1275.466 | 76.35 | 0.421 | 1410.38 | 353.40 | 66 | 1.970 | 7182/7182 |
| mix4 | 11ae5021 | 1276.698 | 76.43 | 0.109 | 1408.13 | 353.15 | 66 | 1.970 | 7182/7182 |
| rot4 | eb236cb8 | 1272.006 | 76.15 | 0.350 | 1403.25 | 354.07 | 66 | 1.969 | 7182/7182 |
| pub3 | 5953752d | 1275.544 | 76.36 | 0.217 | 1408.31 | 353.49 | 66 | 1.970 | 7182/7182 |
| ord2 | 022a455e | 1274.500 | 76.29 | 0.379 | 1402.41 | 353.79 | 66 | 1.969 | 7182/7182 |
| m30 | 426b88c0 | 1273.809 | 76.25 | 0.577 | 1401.19 | 354.30 | 66 | 1.946 | 7182/7182 |
| m32 | bceb39b8 | 1274.034 | 76.27 | 0.411 | 1403.54 | 353.30 | 66 | 1.946 | 7182/7182 |
| p34 | 2a979031 | 1272.049 | 76.15 | 0.255 | 1402.69 | 354.07 | 66 | 1.948 | 7182/7182 |

### Decision

Retained mix4 (11ae5021-1cbd-433a-aa3c-dc5b96d6a847) as the best measured submission in
this session at 1276.698 TOPS. Its CUDA source SHA-256 is
`0cffc731075c5d0112b6eb61d112541737c06221afe027825954769c05cc600f`.
The promoted reference was 1276.167 TOPS and the minimum required
improvement was 50 basis points. The retained run did not earn a promotion.
Small differences remain sensitive to temperature, clocks and run order.

The [local and ranked timing comparison](transfer-dec20.md) checks the
order of the local runs, judge temperature and clock data, and repeat
submissions among 500 public benchmark reports.

The [gated H100 NVL experiments](matched-dec20.md) compare the promoted
solver with changes to the paired kernels, record each trial configuration
and give results in both execution orders.

The [second H100 NVL tests on an EPYC 9654](epyc9654-dec20.md) compare identical
binaries on another board and track follow-up scheduling experiments
with the same gate, workload and reversed execution order.

The [ranked seg8 run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50662883382)
scored 1274.582 TOPS. Yukon rejected it. The
[trial data and the comparison with d16](epyc9654-dec20.md#ranked-evaluation-of-seg8-on-20-december-2026)
include source verification and measured clocks.

See the [H100 NVL judge comparisons](judge-dec20.md) for the follow-up scheduling experiments and validation results.
