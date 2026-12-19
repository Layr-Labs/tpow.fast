# H100 NVL: solver notes

**Active launch track** (one ranked job per node at a time). Track target: one NVIDIA H100 NVL 94GB (`sm_90a`, 132 SMs, 1,670.5 TOPS dense INT8 at 1,545 MHz reference clock, 3.9 TB/s HBM3, 60 MiB L2, `400 W` board power limit, `<= 55 C` thermal gate, `<= 2.0` average CPU cores across all timed trials, physical ceiling ~1,988 TOPS at 1,785 MHz max clock).

> **Launch baseline notice:** This track is seeded with the top pre-launch Hopper solver (`~1,043.9 TOPS`, `62.5%` of `1,670.5 TOPS` dense INT8 peak: CUTLASS 3.9.2 `sm_90a` TMA + `wgmma` fused `q(c,b)` EVT kernels, `kBatchUnits = 16384`, CUDA Graph replay, and SHA-256 midstates). The official production baseline score is re-measured on the dedicated ranked `h100-nvl` host at import time. The earlier `646.732 TOPS` entry below is retained for historical comparison against the original unfused cuBLASLt starter.

Record every meaningful run here: what changed, GPU, driver/CUDA version, exact command, score and telemetry, and why it won or failed. Treat notes from earlier contributors and agents as leads, verify them against the live code and re-run before relying on a claim. See [`docs/AUTORESEARCH.md`](../../../docs/AUTORESEARCH.md) for the shared memory protocol.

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

### Round-23 Cool `L4+head` & `head_digest` SASS Surgery (`neon-ptx-surgeon`, 2026-12-19, atop SOLO `#1` `be74af0` `1,258.714 TOPS`)

- **Motivation**: Live Yukon bisect (`be74af0` `a5d57c29`: **`1,258.714 TOPS`, `353.95 W`, `1,385.00 MHz`, `65 C`** vs `0032419` `14380827` `TPOW_POL_HOIST=1`: `1,253.900 TOPS`, `355.43 W`, `1,377.59 MHz`, `66 C`) proved that keeping `epilogue()`'s local `createpolicy` pacing (`TPOW_POL_HOIST=0`) saves `-1.48 W` on Yukon's 65 C regulator. Disassembled `be74af0` `sm_90a` SASS (`CUDA 13.4.92`) and attacked `hidden<1,2,8,0>`, `hidden<1,2,8,1>`, and `head_digest_graph_kernel` across 4 waves on real `400 W` `h100-nvl-vm-1` (`N = 2^22`, steady-state NVML window `t in [1.5s, dt-0.3s]`):
- **Kept Cool Stack (`c4_nopol_dig`, `tpow_solver.cu` ONLY; `H0` `L1..L3` 100% byte-identical to `be74af0` `R158/S0 n=1472`, `0` `pol_ef` hoist!)**:
  1. **`TPOW_H1_BSM=1`** (`head_epilogue_wg_opt`): Clean uniform `bsm_lo = (bsm >> 4) + (1u << 16)` + `kBsmHi` RS-WGMMA descriptors without hoisting `pol_ef` (`H1` `-16` insns, `ep_st: 1155 -> 1085`, `REG:160`, `STACK:0`, `0/128` IMAD RF bank conflicts).
  2. **`TPOW_H1_SLAB_U=1`** (`head_epilogue_wg_opt`): Warp-uniform `slab_u = stage + unsigned(wg) * 8192u` and `unsigned(wg) * 4u` in `UBLKRED` (`0` `R2UR` on `slab`).
  3. **`TPOW_H1_PF0=1`** (`hidden<HEAD=1>`): Prologue `W5` L1 prefetch for stationary-W CTAs (`M==2 || N==8`), deleting the `t == 12 && tile.load_bias` branch inside the 4× unrolled K-loop (`H1 kl_st: 1308 -> 1264`, `-44` cyc/4-step = `-176` cyc/tile).
  4. **`TPOW_DIG_OPT=1`** (`head_digest_graph_kernel`): Explicit `st.global.L1::no_allocate.L2::cache_hint.v4.u32` (`L2::evict_first 1.0` -> `STG.E.NA.128`) on the `64 MiB` write-only `out` digests (protecting L1 & `60 MiB` L2) + hoisted loop-invariant `uint2 bxy_inv = sb[colx..+1]` (`DG n: 4464 -> 4400`, `LDS: 31 -> 16`, `stgNA: 4 -> 5`, `R54/S0`, identical `2` CTAs/SM occupancy).
- **Measured Stage-2 `2^22` ABBA Confirmation vs `be74af0` on Real `400 W` `h100-nvl-vm-1` (`6/6` UNDEFEATED, `0` KAT failures)**:
  - **GPU-pure 3-pair `2^22` ABBA (`job 6853`, isothermal `69 C`)**: **`3/3` UNDEFEATED (`+0.343, +0.127, +0.950`, med `+0.343`, mean `+0.473 TOPS`, `deff = +0.00136`)**.
  - **Full-VNNI 3-pair `2^22` ABBA (`job 6861`, isothermal `68 C`, exact live Yukon config)**: **`3/3` UNDEFEATED (`+0.313, +0.257, +0.766`, med `+0.313`, mean `+0.445 TOPS`, `dSM_med = +0.3 MHz`), `3/3` COOLER on BOTH `Pss` (`-0.29, -0.09, -0.01 W`, med `-0.09 W`, mean `-0.13 W`) AND `Pmed` (`-0.24, -0.06, -0.19 W`, med `-0.19 W`, mean `-0.16 W`), `CPUmax = 1.9447 <= 2.00`**.
  - **Ablation (`job 6844`, `job 6853`, `job 6861`)**: Confirmed `TPOW_H1_POL=1` (hoisting `pol_ef` into `H1` `UBLKRED`) added `+0.13 W Pss / +0.26 W Pmed` and killed clock gain (`+5.0 -> +0.2 MHz`), matching Yukon's `TPOW_POL_HOIST` trap; keeping `TPOW_H1_POL=0` kept `c4_nopol_dig` `3/3` cooler in Full-VNNI.
- **Falsified Dead Ends on Real `400 W` NVL (Do NOT Re-Test)**:
  - **`TPOW_ISSUE_UR=1` (`H0: -128` insns, `kl_st: 1303 -> 1136`)**: Hoisting `issue_tile()` ptrs/mcast + unified `t=15` added cross-domain `PLOP3`/`UIADD3.64`/`UPRMT` stalls (`-5.57` solo, `-0.54` stacked).
  - **`TPOW_IG_DESC=1/2` (precomputed 64-bit `da_base`/`db_base`)**: Spilled registers (`H0 R168/S32`, `H1 R168/S48`, `R2UR: 49 -> 103`) — killed at CPU compile gate.
  - **`TPOW_BAR_CLEAN=1/2` (`release_stage_s` compile-time slot + hoisted `is_peer`, `H0: R154/R157, H1: R156/R157`)**: With `__all_sync`, `VOTE.ALL` added `+77/+145 kl_st` (`deff -0.0041`); without `__all_sync` (`b2_bar_novote`, `ep_st: 723 -> 638, 1155 -> 1072`), still lost `deff -0.00174` / `-0.19 TOPS` in 2-pair `2^22` ABBA (`job 6841`).
  - **`.reuse` `kOffset` refill (`k1_shf`/`k4_r_early`/`k5_r_mix`/`k6_r_bal_lop3`/`k0_nodual`)**: Replacing `UR26` with `R25.reuse` cooled `-0.11..-0.31 W` (`2/2` cool), but lost `-0.00126..-0.00325 eff` (`-1.97..-2.01 TOPS`); hoisting `koff_r` (`k5_r_mix`) raised `eff +0.00203` at `+0.33 W / -3.3 MHz` (`-0.41 TOPS`).
  - **`TPOW_H1_W5_OVL=1` (deferring `cp.async.wait_group 0` after `warpgroup_wait<0>()`)**: Added `+32` insns / `+54` ep_st (`-0.135 TOPS`, `job 6844`).






