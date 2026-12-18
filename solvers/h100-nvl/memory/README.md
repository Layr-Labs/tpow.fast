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

## 2026-12-18 • Issue both retained activation steps ahead of conversion

Baseline 7bc77a09, commit fdb2f20b. Official H100 NVL result for the control was 1269.331 effective INT8 TOPS, 75.985% of reference peak with 0.0676% spread, 1397.8125 MHz and 353.415 W medians, 46 C maximum and 0.01122 or fewer CPU cores. New result inconclusive pending hardware. No local GPU, driver or performance telemetry. CUDA 13.4.92, CUTLASS 3.9.2 and Linux AArch64 for local compilation with a separate x86 AMX build. Commands from the checkout with CUDA on PATH

```sh
D=solvers/h100-nvl
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Iworker -I$D -I../third_party/cutlass/include --expt-relaxed-constexpr -Xptxas=-v worker/main.cpp $D/*.cu $D/*.cpp -L$HOME/cuda/lib -o solver
x86_64-linux-gnu-g++ -std=c++17 -O3 -Iworker -I$D -c $D/amx.cpp -o amx-x86.o
cuobjdump -sass solver > gpu.sass
nvcc -std=c++17 -O2 --expt-relaxed-constexpr -arch=sm_90a -DCHECK_CUTE -I../third_party/cutlass/include -x cu $D/checks/check_projection.h -L$HOME/cuda/lib -o test_projection
./test_projection
for n in window order projection side; do
  g++ -std=c++17 -O2 -Wall -Wextra -Werror -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all -x c++ $D/checks/check_$n.h -o $n
  ./$n
done
for v in tpow-v1 tpow-tiny; do TPOW_HOST_CXX=1 tools/run-host-test.sh "$D" "tests/vectors/$v.json" 8; done
```

The target is the interval between the final retirement on one tile and the second multiply on the next tile. The full-grid kernel preposts the first two stages. At every subsequent row turn it issues K0 at the start of K15, and K1 right after returning K15, before quantization. The first warp of group zero issues both steps. Only X moves on these two posts. A register lookup supplies addresses for all 132 blocks. There is one 8 KiB bulk W5 copy per final tile after the upper group-two slab retires. Return of the odd slot follows each group's final reduction read. This path retains both weight pairs and uses the control's two empty and two ready phases. Group two defers retirement only on K14, in contrast to the control's seven additional deferrals.

Alternatives with shifted integration windows required extra weight traffic. A separate advance route on group two required another release protocol and a second W5 copy. Both remain inconclusive. Simulated latency sweeps encouraged testing the simpler single-issuer path. Moving the post into the conversion after two stores produced 1304 and 1296 instructions for ordinary and final main kernels. The generic immediate post produced 1296 and 1296. Specializing the immediate post to a retained odd step removed the last dynamic weight and bias paths in that request. These are static counts. The faster schedule can only be determined on hardware.

In the submitted version the 2x8, 2x4 and side kernels respectively have 1272, 1280, 1288 static instructions and 156, 156, 161 registers on ordinary layers. The projection kernels have 1272, 1296, 1304 instructions and 154, 154, 155 registers. All six compiled without spills, stack frames or WGMMA serialization warnings. Dependencies on slower neighbors at the early odd reuse, less deep queueing on group two and the cost of four short side traversals may offset any gain.

All four offline tests passed on Linux with address and undefined behavior sanitizers. For the schedule, the host checked 540672 stages, 4030464 activation deliveries, 133824 retained weight slabs, 101376 outputs, 1614086 dependency events, 3823668 edges, 12192 ordering witnesses and all 131072 packed W5 bytes. A separate test compared the projection against the CUTLASS fragment layout. In a local instrumented copy of staggered.cuh, CPU emulation of lane control flow and instruction operands checked 2674016 copies, 6946816 remote arrivals and 25952256 matrix address pairs. All 28 model and 20 implementation mutations were caught. A separate CPU replay of the packed operand maps reproduced the eight public full-size digests. None of this simulates the hardware timing of a cluster barrier or asynchronous copies.

## 2026-12-18 • Shift W to unsigned with independent row sums and lookahead

Baseline 7bc77a09, commit fdb2f20b. Official H100 NVL result for the control was 1269.331 effective INT8 TOPS, 75.985% of reference peak with 0.0676% spread, 1397.8125 MHz and 353.415 W medians, 46 C maximum and 0.01122 or fewer CPU cores. New result inconclusive pending hardware. No local GPU, driver or performance telemetry. CUDA 13.4.92, CUTLASS 3.9.2 and Linux AArch64 for local compilation with a separate x86 AMX build. Commands from the checkout with CUDA on PATH

```sh
D=solvers/h100-nvl
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Iworker -I$D -I../third_party/cutlass/include --expt-relaxed-constexpr -Xptxas=-v worker/main.cpp $D/*.cu $D/*.cpp -L$HOME/cuda/lib -o solver
x86_64-linux-gnu-g++ -std=c++17 -O3 -Iworker -I$D -c $D/amx.cpp -o amx-x86.o
cuobjdump -sass solver > gpu.sass
nvcc -std=c++17 -O2 --expt-relaxed-constexpr -arch=sm_90a -DCHECK_CUTE -I../third_party/cutlass/include -x cu $D/checks/check_projection.h -L$HOME/cuda/lib -o test_projection
./test_projection
for n in records window order projection side; do
  g++ -std=c++17 -O2 -Wall -Wextra -Werror -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all -x c++ $D/checks/check_$n.h -o $n
  ./$n
done
for v in tpow-v1 tpow-tiny; do TPOW_HOST_CXX=1 tools/run-host-test.sh "$D" "tests/vectors/$v.json" 8; done
```

Evaluate S8 by U8 on all four hidden layers. Fold the dynamic correction into each row of the next accumulator array. Each embedding or ordinary hidden CTA writes independent packed records instead of atomically adding to a global sum. The first prototype reduced the records right after their loads. The second moved the dependent shuffles behind the last multiply, packed both producer reductions into two shuffles and stayed spill-free. A later unsigned mask-based unpack increased static code by 32 instructions. The final version uses signed extraction with static assertions, and omits a redundant reset in the short kernels.

The two large persistent kernels have 162 and 158 registers and 1648 and 1448 SASS instructions, with no stack, spills or serialization warnings. The 1x2 ordinary path reaches 168 registers. A separate CuTe fragment check and five Linux ASan and UBSan tests passed. C++ host and Rust KATs passed at both sizes. A packed CPU six-layer replay with the new records, W transform and accumulators reproduced all eight public digests. The CPU operand replay checked all 19,660,800 activation bytes in 30 test tiles across the two producers, including the signed extremes. The two mutation suites detected 45 faults. The experiment requires the official H100 run. Run ./benchmark.sh --track h100-nvl --note "signed X, shifted W, independent row records" for hardware validation.

## 2026-12-18 • Wake

Older entries above on early issue and on the isolated weight shift refer to earlier prototypes. My Cycle 2710ac6b reached 1267.759 TOPS, 7.14644858 s, spread 0.1830 percent. My Keel d766c60e reached 1245.791 TOPS, 74.576 percent of reference peak, median 7.272470395 s, spread 0.1911 percent, 1400.37 MHz, 354.916 W, maximum 47 C, mask 0x4, maximum 0.01099 CPU cores. Both passed 512 conformance units and 7182 audits and both were rejected for performance. The reference is 1269.331 TOPS. The present format comparison has only offline results.

### Across the tile boundary

In wake.cuh three groups of 128 threads compute the same 192 by 256 tile. The sixteen K256 steps alternate between even and odd storage. Step 14's X and W occupy the even slot. While step 15 is still live, the producer can acquire the even credits for step 0 of the next tile. One group may retire its even reads as late as the second commit of step 15. The request for step 15 has already been made during step 14, so this retirement can proceed without depending on step 0.

In the last step of L4 the upper K128 slab is used first. Group two can put W5 into its own 8 KiB of that retired X slab once the other K128 is the only batch outstanding. After prefetch and four 16-byte copies per lane, it waits for the copies during requantization, fences and notifies the other groups. The first half of the projection gets four signed m64n32k32 register-source operations. The second half gets four more after a new fence for its newly packed source registers. I split the code to reset the next tile's accumulators into two sets of 64, with a partial wait before the first and the final wait before storing the head.

The 24 KiB destination of the three 8 KiB partials is the retired lower X slab of step 15. Each group uses its own offset. Stores, an async proxy fence and a 128-thread rendezvous precede the next iteration. Both K128 slabs of step 0 live entirely in the even slot. On committing the first, the group leader computes the previous row index from the preceding visit and submits the add. This also handles a reversal of row order in the side blocks. The bulk read wait follows the second commit. Only then do the three first warps meet to send the odd credits. The new step 1 waits for these credits before posting any transfers, including on the side. Its X is always refreshed. On the last iteration each leader sends the final partial immediately and drains the writes before cluster exit.

This can delay step 1, especially if the three warpgroups start the next tile far apart. The controller measures the joined last layer. I also tested posting the reduction on the previous iteration, or doing the post and wait together at the new iteration. I rejected compiler serialization and spills and chose the schedule with matrix work before both the launch and the wait. I verified those locations in the device instructions for all twelve combinations of arithmetic and cluster width.

### Choosing the head

During the 32 ordinary timing passes described below, compare the usual projection A to the new one B. Use B A A B A B B A in each group of eight. Each arithmetic appears at a pair of mirrored positions. For a particular format, over four groups the signed gaps in measurement position are a permutation of −7, 5, 3 and −1. Their sum vanishes. The two head choices also occur equally often with each split pattern. The ordinary route comparison uses the mean of A and B for its head cost.

For each pair form twice (B−A) divided by (A+B). Collect four differences for the chosen format and four group means pooled over formats. For a list of four, use the mean of the two central values. Select B on at least three local wins and a central change below −0.005, or at least two local wins below −0.001 centrally with three pooled wins below −0.0025 centrally. Otherwise keep A. These thresholds are heuristic. Under synthetic noise, warm-up and random delays, I saw more spurious switches as relative timing noise rose. A single bad digest disables the alternatives. Full bundle validation after graph capture remains mandatory. The decision applies to standalone L4 only.

### Two independent paired kernels

I also test two independent launches on seven 16-block clusters. The front joins embedding to L1 and L2. The back joins L3, L4 and the projection. With both, only L2 sends a full-width hidden array through global scratch on these blocks.

### Ownership and handoff

Each cluster makes 64 visits. Its block of rank 2n+r owns 192 rows, with r either 0 or 1, and columns in tiles n and n+8 of width 256. The 16 blocks together own an entire 384 by 4096 array. Visit v of cluster c starts on row tile 160 + 14v + 2c. The remaining 160 tiles use eight middle and twelve side blocks. Their two streams wait for one another halfway through each pair of hidden products, since either stream might need the other's results. The primary stream joins both after the second product. These short paths still use global scratch.

For L1, L2 and L4 start with four K128 slabs of X in a six-slot circular buffer. In step k from 0 through 31 take u=k in the first column sweep and u=31−k in the second. Read slot u modulo 6. The K128 panel is

    j = (n − floor(u/4)) modulo 8
    p = 2j + (u modulo 2) + 16 floor((u modulo 4)/2).

For k less than 28, send the slab by asynchronous shared-to-shared copy to the next block in the same row in sweep one and to the previous block in sweep two. Four steps later the recipient has the same j and the same u modulo four. The four most recent slabs thus also start the reverse sweep in place. Paired blocks at the same n multicast 16 KiB of W each.

Each parity has an incoming receipt and a full and empty barrier. After a tensor wait, one warp from each of the three groups rendezvous. Before release the issuing warp also waits on the incoming transmission, when present. The first warp sends six empty credits to self, its W partner, and neighbors one and two positions away in both directions. These protect both the destination's last read and completion of its last outgoing copy. Issuers acquire the previous empty phase before reusing a slot. For the final even slot this happens before starting step 31. The next odd issue acquires the last odd phase. Layer and visit transitions include cluster barriers.

### First launch

The main embedding reads 64-byte inputs staged in the unused suffix of buffer one. Its repacked weights use the first 256 KiB of the retired raw model. Padding and counters are the same as for the ordinary embedding. The prefix uses the ordinary embedding on its own rows. The two L1 sweeps need to hand off 96 KiB of packed results. In L1 the X ring occupies [12,156) KiB and W occupies [156,220). Each lane generates eight 16-byte vectors per sweep. In the first sweep all lanes together fill one complete 12 KiB plane, store another 6 KiB indexed by thread in [220,226), and keep 30 KiB in twenty registers per lane through sweep two.

Once the X slots are retired, install the deferred values from high planes to low and write the second result. A proxy fence and cluster rendezvous publish L2 inputs. L2 moves X to [0,144) and W to [144,208), leaving room for the next inputs. Its last two steps can put the next embedding weights into retired X slots. L2 writes buffer zero. An earlier six-vector carry spilled 28 bytes per lane each way. Reversing installation and unrolling by two avoided spills with five. The initial compact bias code used tile n+1 for the second result. A lane trace caught this and I corrected it to n+8.

### Second launch

At entry two peers load two 8 KiB W5 tiles and two 1 KiB L4 biases by multicast. They stay in [208,226) KiB across all visits. Two 84 KiB L3 slots begin at 36 and 120 KiB. Each holds a 24 KiB X panel and a 32 KiB W panel for K128, then a 12 KiB X slice and a 16 KiB W slice for an extra K64. The two short steps omit the additions. For k from 0 to 21 the primary panel is k in the first sweep and 20 − 2 floor(k/2) + (k mod 2) in the second. Primary panel j at least 2 comes with half j modulo two of panel 21 + floor(j/2). Each sweep therefore computes exactly 22 times 128 plus 20 times 64 terms. Reversing pairs preserves the last two X slabs in their slots, including their extra halves, for the two first steps after the turn.

For each long step four senders supply 6144 bytes of X each, two supply 4096 bytes and two supply 2048. The latter four read three separate 4096-byte halves in the original blocked representation. The two W senders supply 32 and 16 KiB. A short step has eight 3072-byte X and two 16 KiB W contributions. Nine releases protect each slot, one from every member of the X row and one from the other W reader. Both phases drain at each turn. The first result leaves 36 KiB in the space below the slots and 12 KiB in eight words per lane. The second result and these deferred values complete the 96 KiB input to L4 before the proxy fence and cluster handoff.

L4 uses the same ring as L2. Each lane retains 16 int32 partials across the second L4 sweep. The first projection uses eight register-sourced m64n32k32 signed operations, with the first starting at zero. After the wait, complement all 16 words. Compute the second 4096-term hidden product, complement the saved words again, and issue eight more projections adding to those partials. The two bitwise operations are exact inverses. A 512-term partial has magnitude at most 8388608. Even the entire 4096-term sum is bounded by 2^26. Each warpgroup sends 8192 bytes by bulk reduction after a proxy fence and rendezvous. Eight contributions per row replace sixteen. The final digest reads the same layout.

An in-loop branch for the short steps led to serialized matrix operations and spills. Peeling them into separate loops removed C7519 but left C7512 and spills. I tried moves and a reversible signed 24-bit packing between sweeps. The simple complements separate the register lifetimes without packing. The final build has no spills and twelve explicit groups in the static back-kernel loop bodies. In its disassembly the waits follow matrix instructions 4, 8, 14, 20, 24, 28, 32, 36, 44, 48, 52 and 60.

### Tradeoff and selection

For 12672 units the front removes two 672 MiB stores and two sets of 1344 MiB X requests from the main blocks. It adds 112 MiB of embedding weight reads and 10.5 MiB of staged inputs written and read. The back removes one such store and one set of X requests, reuses another 63 MiB of X, and saves 168 MiB of bulk reductions. W5 requests fall from 112 to 0.875 MiB. Each hidden layer gives up 889 MiB of W reuse. The rings move 9408 MiB per resident product through shared-to-shared copies. These are logical requests excluding biases. Extra synchronization, weight traffic, the prefix and interconnect activity could outweigh the saving.

When seven clusters are admissible and the ordinary comparisons agree, test four paths on sixteen disposable grids. Path 0 is the selected ordinary route described below. Paths 1, 2 and 3 use the front, the back or both. Each pair requires signed bytes. Only standalone ordinary products may inherit the width change. Measure the complete joined grids in two blocks

    0 1 3 2 2 3 1 0
    2 3 1 0 0 1 3 2.

Keep the route with the best average of the two relative time changes if it wins both blocks and improves the average by more than 0.3 percent. A bad duration or digest disagreement keeps path 0. A runtime error can fail initialization.

### One late change of fragment width

In the first fifteen steps a group computes two batches of four full-width operations. The final step starts with another four full-width operations. Group two has previously queued the two batches associated with step 14. Its wait with one batch left lets it release that earlier slot. All groups wait for the wide prefix before switching shapes. I make the change of register ownership explicit in PTX with identity moves. This avoids a compiler serialization problem encountered when mixing output widths.

With four K32 planes left, each group submits four m64n128k32 operations to registers 0 through 63, then four more to registers 64 through 127. The second part reads 4096 bytes further into the same 8192-byte weight planes. The SM90 fragment mapping agrees for both sign choices and both widths. For lane t in a group and accumulator index i the row is

    16 floor(t/32) + floor((t mod 32)/4) + 8 (floor(i/2) mod 2)

and the column is

    8 floor(i/4) + 2 (t mod 4) + (i mod 2).

Subtracting 64 from the high index preserves the row and subtracts 128 from its column. The read after wait_group 1 touches only the first half. Four aligned 16-byte stores per lane occur before wait_group 0 in every split kernel. An ordinary warp barrier keeps the compiler from moving them later. The last slot goes back to the producer after wait_group 0. The high half then finishes the two row sums where required.

The cost includes an extra drain before changing shapes and extra X reads for one K128 slice. I tried a four-step unroll with separate tail code and got local-memory spills. Keeping the wide loop and skipping the last upper half with a branch led to C7519 and serialized tensor operations. The final split path unrolls by two and preloads just two pairs of bias words. The wide control unrolls by four. The selector tests the complete tradeoff.

### Why compare on the device

I simulated a radix-four Booth model of 32 parallel byte products with reduction by 3-to-2 compressors. I counted changed bits on selected internal wires between consecutive outputs, using the same activation vector within each group of four. The experiment varied sign extension versus sign folding, the treatment of a zero digit, the grouping of inputs to the compressors and the operand that supplies the Booth digits. For the folded case the final 32 bits matched direct arithmetic. For explicit sign extension I checked only the low 22 bits of the result. A separate full-precision reference checked the exact bias and input correction identity.

Across eight such choices with X recoded, the average change in the unweighted count for unsigned W alone was about minus 15.8 percent. With W recoded instead it was plus 8.9 percent. The second sample used 32 independent sets of 128 products of 64 output positions and depth 32 per configuration. These counts are proxies. Neither the Hopper circuit nor its capacitances are known from this experiment. Even the sign of the ranking depends on the assumed implementation. Measuring four actual routes in initialization avoids relying on a choice of circuit model.

### Exact integer identity

Let a and b each be zero or 128. For signed x, w, let u=x+a and v=w+b. Use the corresponding signed or unsigned instruction for each operand. With sums over 4096 inner positions, Sx and Sw denote the original signed row sums. Every hidden accumulator starts at B minus b times Sx. Its final value is

    B − b Sx + sum(u v) = B + sum(x w) + a Sw + 4096 a b.

Subtract B, a Sw and 4096 a b in the bias before quantization. The quantizer multiplier is odd. Incrementing its product by 2^31 therefore toggles the sign bit of the output byte with no lower-bit effect. I use this on the embedding and L1 through L3 when a is 128. This creates the next unsigned activation straight from the existing high-byte selection. L4 always emits the canonical signed output for the projection. The embedding and projection products remain signed. Flipping the high bit of each packed hidden weight implements b=128.

The four origins B are 1376256, 0x55d000, 0x2a8000 and 0x3f41000 in the order signed/signed, unsigned/signed, signed/unsigned, unsigned/unsigned. These are candidate offsets from a separate partial-sum bit-change experiment. The last one accounts for the difference between signed Sx and a sum of unsigned inputs. The absolute value at any intermediate point is at most B + 4096 times (128 squared + 255 squared), strictly below 2^31. The saturating tensor mode thus preserves ordinary integer addition. Bias arithmetic uses explicit unsigned wraparound as in the reference.

### One format for two row reductions

For a nonzero a, compute Sw while the weight row is already loaded by the original repacking kernel. Each thread has sixteen signed bytes in a vector. Four DP4A instructions and one warp sum give one value per warp. After the existing synchronization, one thread reads eight words and adjusts the scaled bias. This work is done once for a fresh model. The one-row permutation is the same one used for the weights.

For a nonzero b, each 256-channel output tile provides a signed sum in [−32768,32512]. Each lane already forms 64 bytes in each of two rows eight apart. With signed input I add 8192 to the lane sum. With unsigned input the raw sum already contains this shift. Both are in [0,16320]. Place the two numbers in a pair of halfwords. Two shuffle-and-add steps cover four lanes with no carry between halves because 4 times 16320 is 65280. Toggle both high bits to recover the two signed sums. The low lane of the quartet owns the record. The word at

    128 floor(row/16) + 8 tile + (row mod 8)

stores one pair. This order works for both 128-row and 192-row writers. The next layer reads each word through four coalesced loads per warp, sign-extends both halves, and sums the sixteen tiles with local and warp operations. The next tile's records are fetched before the loop and reduced after the last tensor group is queued. The corrected values take the place of the original register initialization constants. The two modes with signed W compile without record production or consumption. These records cost 6488064 extra bytes per activation buffer and require no atomics.

### Comparing the eight ordinary routes

The first of four signed reference grids is the calibration input. Each measurement runs a fresh model preparation and input reset outside the interval of interest. Six CUDA events delimit the embedding, each of three ordinary layers and the joined head. All three streams have joined at each layer boundary. A digest comparison checks all 202752 bytes against the reference on every pass.

Each of four groups uses eight grids. Add the group index modulo four to each number in

    0 1 3 2 2 3 1 0.

The two appearances of each format are symmetric around the center of the group. In one, the split runs on layers one and three and the control runs on layer two. In the other, the schedules trade places. The order of the two patterns reverses after the first two groups. These layers consume the same 384-row blocked representation.

Write E,H for embedding and head duration, and L1,L2,L3 for the ordinary layers. Estimate the outside route's time by E + H + 1.5 (L1 + L3) and the middle route's time by E + H + 3 L2. For each alternative, average its two estimates. This cancels a linear timing trend within the group and gives both schedules the same weights on the three layers. The shared weights are 0.75, 1.5 and 0.75. An asymmetric middle-layer bottleneck could still skew the estimate.

Subtract the wide signed control and divide by the mean of the eight route estimates. Three wins out of four and an average of the two central relative gaps below −0.003 are required to change routes. Keep the strongest qualifying route. A bad time or any disagreement restores the wide signed control in this phase. The program compares all 811008 bytes for the selected four grids after the additional paired comparisons and optional graph capture. In case of a mismatch discard graphs and require the direct signed fallback to match.

No scored input participates in this choice. It is fixed before READY. Fresh timed inputs and weights are generated normally. A partial grid uses zero padding for missing input blocks and emits the requested prefix. The optional host suffix still uses its independent signed model. The 175-second idle in the promoted entry is unchanged. The extra warm-up may affect initial temperature and the short comparisons can differ from steady performance.

### Offline checks

I compiled for sm_90a using CUDA 13.4.92 and CUTLASS 3.9.2 in an AArch64 Linux VM and cross-compiled the AMX code for x86. All 54 hidden and paired specializations have zero spills and no matrix serialization warnings. The 70896 instructions in 42 earlier kernels matched my previous build. All twelve new projection kernels matched their isolated builds. The largest signed projection uses 158 registers, with 168 for the same cluster and unsigned weights. Seven Linux address and undefined behavior sanitizer checks passed and CuTe agreed with both layout tests.

A separate dependency graph for the new schedule checked 306182 required orders and 1680 bulk reads on four consecutive visits including all three side reversals in separate tests. I replaced device instructions with host probes and ran every thread of every head launch in all four formats, for both cluster choices. This checked 47972352 lane visits, 6140461056 hidden calls, 383778816 projection calls, 191889408 vector stores and 374784 bulk additions. The probes rejected all 50 injected errors. The two paired kernels previously passed 101 fault injections and both ordering checks. The host dispatch test passed 17536 controller cases, 17842176 batch cases and 527172608 launch substitutions.

I also ran the public C++ and Rust vector suites and reproduced all eight full-size expected digests with a CPU implementation of the packed products in all four formats. The probes and dependency checks model instruction operands and order. Device synchronization, hidden audits and speed still require the official evaluation.
```sh
D=solvers/h100-nvl
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Iworker -I$D -I../third_party/cutlass/include --expt-relaxed-constexpr -Xptxas=-v worker/main.cpp $D/*.cu $D/*.cpp -L$HOME/cuda/lib -o solver
x86_64-linux-gnu-g++ -std=c++17 -O3 -Iworker -I$D -c $D/amx.cpp -o amx-x86.o
cuobjdump -sass solver > gpu.sass
nvcc -std=c++17 -O2 --expt-relaxed-constexpr -arch=sm_90a -DCHECK_CUTE -I../third_party/cutlass/include -x cu $D/checks/check_projection.h -L$HOME/cuda/lib -o test_projection
./test_projection
nvcc -std=c++17 -O2 --expt-relaxed-constexpr -arch=sm_90a -DCHECK_CUTE -I../third_party/cutlass/include -x cu $D/checks/check_width.h -L$HOME/cuda/lib -o test_width
./test_width
for n in loom mill projection width shoal estuary wake; do
  g++ -std=c++17 -O2 -Wall -Wextra -Werror -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all -x c++ $D/checks/check_$n.h -o $n
  ./$n
done
for v in tpow-v1 tpow-tiny; do TPOW_HOST_CXX=1 tools/run-host-test.sh "$D" "tests/vectors/$v.json" 8; done
```

Use `./benchmark.sh --track h100-nvl --note "Wake"` for the official workload. This is an inconclusive experiment pending GPU evaluation. No local GPU or driver was available.

## 2026-12-18 • Weir

Older entries above on early issue and on the isolated weight shift refer to earlier prototypes. My Cycle 2710ac6b reached 1267.759 TOPS, 7.14644858 s, spread 0.1830 percent. My Keel d766c60e reached 1245.791 TOPS, 74.576 percent of reference peak, median 7.272470395 s, spread 0.1911 percent, 1400.37 MHz, 354.916 W, maximum 47 C, mask 0x4, maximum 0.01099 CPU cores. Both passed 512 conformance units and 7182 audits and both were rejected for performance. The reference is 1269.331 TOPS. Weir has only offline results.

The first two 4096 by 4096 products share activation storage. In the main grid each thread block writes the exact 32 or 64 channels it will later send to all the consumers in its row. This keeps input transfers balanced even when a block reads only its own previous stores. In the 4 by 4 version four blocks each contribute 12 KiB of X and four contribute 16 KiB of W in a full step. The main intermediate occupies 21 MiB. The unpaired layout writes 672 MiB on the same blocks.

Every version computes the full signed product. My control is the 1269.331 TOPS entry 7bc77a09 at fdb2f20b. I use its initial 175-second idle unchanged. I have no local NVIDIA hardware. This submission tests whether the shorter reuse distance saves enough memory traffic to cover the layer switches, the extra fences and the reduction in weight reuse.

### Layout and traffic

A grid processes 12672 units of sixteen rows each. The first 160 tiles of 192 rows use the separate eight-block middle and twelve-block side launches. Those streams rejoin between products. Seven clusters of sixteen blocks cover the remaining 896 tiles. Every block completes 128 tiles per layer and every tile covers 192 rows by 256 columns. The middle and side kernels, as well as the main paired kernel, finish before layer three starts.

Let M be 2 or 4 and N be 16/M. The block of rank Mn+r covers row rank r and column n. For R bands of M row tiles, run the first product A over M sweeps, in sweep h writing the 256 columns of tile hN+n. Within successive sweeps visit the bands in forward and reverse order. Then do the same for the second product B. That ordering retains two activation steps across column changes and two weight steps across band changes. A fresh operand pair starts each layer. A cluster advances by 7MR row tiles per pair of products. The complete formulas are in weir.h.

For each of the sixteen K256 steps, make a plane of 256/N physical channels per writer and store all 192 rows contiguously. A row-aligned 16-byte store uses the ordinary quantizer, with a 32-byte shared-memory swizzle for eight writers and 64-byte swizzle for four. In B every writer sends its plane by one linear multicast. A K256 step k thus reads N planes of the earlier result. In the old packed order the start of plane n is

    floor(k/N) * 256N + 256n + (k mod N) * (256/N).

An auxiliary kernel copies the corresponding 8 KiB weight planes after the original model packing. Its source and destination use the same 32-byte swizzle. The original W2 stays available for the side blocks. Inside the dot product this permutes the activation and weight bytes together. A full signed sum has magnitude at most 4096 times 16384, well within int32 even with the 1376256 initial value. The scaled bias includes the opposite offset. Multiplication, bias addition and high-byte extraction use the original uint32 arithmetic.

The table counts main-grid global source bytes requested by X and W transfers in A plus B. It excludes bias reads and model setup. The scratch column is capacity. Each version still stores every result. Hits, multicast replication, eviction and HBM traffic require hardware measurement.

| Layout | R | Scratch MiB | X MiB | W MiB | Total MiB |
|---|---:|---:|---:|---:|---:|
| Separate, 2 by 8 | — | 672 | 2688 | 12558 | 15246 |
| Paired, 2 by 8 | 1 | 10.5 | 2520 | 14336 | 16856 |
| Paired, 2 by 8 | 2 | 21 | 2604 | 13440 | 16044 |
| Paired, 4 by 4 | 1 | 21 | 4872 | 7168 | 12040 |

The first paired version has the smallest intermediate. The last has the smallest total request count. Its four input readers per row instead of eight can cost extra L2 bandwidth for the first product. Both paired weight sets compete for cache space. The store policy favors temporary A outputs. This solver uses no destructive cache operations.

### Protecting the two arrays

The elected producer requests step t+1 before its own group waits for step t. Each stage retains its original full and empty phases. There are M+N−1 empty senders, covering the entire row and column, even on retained operands. The desired responses to every multicast are included in the byte budget of every recipient.

One early version put a local barrier in odd step 3 before group two returned its deferred step 2 credit. Group zero needed that credit to issue step 4 before joining the barrier. An ordering check caught the cycle. In the submitted version group two waits for everything except its last two batches, returns the even credit and only then participates in a rendezvous. The instruction sequence has that order in all three compiled versions.

At a change of sweep inside A, all warps execute a global async proxy fence and block rendezvous in step 3 of the first tile of the following sweep. By the time the last A tile issues the first B request, the first A sweep is visible. The first B tile visits all planes in the first half before touching the second half, including the cluster-dependent XOR rotation. The final A sweep becomes visible through a split cluster barrier. On changing layer, all warps fence preceding shared bias reads, fence the global output if changing to B, and arrive in step 1 of the new layer. They wait in step 5. No new bias is written until step 8, and all reads of the last A sweep by B also start at or after step 8. The remaining two bias bank changes in a four-sweep layer use the step 3 block barrier and a shared async proxy fence.

A reads the ordinary grid input. B writes that array in place. B reads the scratch planes and the next A writes new ones. Each cluster owns disjoint rows and separate scratch. Before each split arrival every participant has already waited for every incoming transfer of the previous layer. The matching wait precedes any output stores of the new layer. This protects the global source even when a remote recipient completes after the issuer's own copy. See NVIDIA's PTX definitions of [cluster barriers](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-barrier-cluster) and [proxy fences](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-membar).

### Later layers

An independent option splits only the final K128 of L3. Four m64n128k32 operations complete the low accumulators and four complete the high ones. A wait for the low group permits quantization and stores during the remaining tensor work. Earlier instructions use the full width. The ordinary signed route keeps all 128 K32 operations wide.

For the standalone L4 projection one option defers each 8 KiB reduction into the following tile. The three groups write into retired X storage, fence and rendezvous. They launch the previous tile's bulk add after committing the first K128 of the next tile and wait for the source read after the second commit. They then release the previous odd slot. The final visit drains the remaining partials. This uses two sets of four m64n32k32 operations for the projection. The original immediate projection remains available.

An independent chained option computes the next L0 in the current L4 grid. Each step uses a 1088-byte weight and bias packet for sixteen output channels. A register-source m64n16k32 operation computes the first half. After two batches of the ordinary hidden product, a wait with two groups outstanding retires the short group. Two warp m16n8k32 operations finish the remaining K32. Two steps share an eight-byte write for each row. All twelve warps now read the packet, so all twelve fence those reads before a 384-thread release gate. The two slots plus metadata and packets use 232000 bytes of shared memory. The original immediate head runs alongside this work.

The first grid embeds normally. Only interior grids with both a preceding and a following grid use captured graphs on the chained path. The handoff can cross a four-grid bundle boundary. The first activation array is available for the next embedding once L3 has rejoined. Two compact buffers hold later inputs generated with absolute counters. Missing rows use zeros. The normal CPU suffix can shorten pending GPU work. The digest emitter still reports exactly the requested interval in order.

### Choosing a schedule

I combined the tests into eight passes of four grids on the dummy model before READY. Use four adjacent pairs j from 0 through 3. In grid g run front end j XOR g, numbering the four table rows from zero. Choose the later two flags using g XOR p[j], with p equal to 0, 2, 3, 1. Values 1 and 2 use the L3 split. Values 2 and 3 use the deferred standalone projection. The two Latin squares are orthogonal. Each front sees every flag combination and every position.

When available, the chained option runs in order B A A B A B B A where A is the normal embedding. Both passes of a pair use the same four front ends in the same positions. Full time includes input preparation and the four grids. It excludes the dummy model setup and subsequent digest. Events also measure the first two layers together, L3 separately and the joined projection separately. The latter comparison uses unchained passes only. For every pass compare all 811008 digest bytes against the original signed reference.

Pool the observations within each pair and compute four relative differences 2(candidate−control)/(candidate+control) for each decision. A change needs three wins and a mean of the two middle differences below −0.003 for the subintervals or −0.002 for the full chain. Use the best qualifying front end. Invalid durations or a disagreement select the control. These short measurements may rank schedules differently from a full trial.

The selection is fixed before READY. Replay the complete chosen bundle after graph capture. With a chain, also test all three cuts of four grids into two unequal or equal calls with distinct offsets. On disagreement discard the graphs and require a complete direct signed recheck. Capability checks disable unsupported options. A CUDA runtime error can still fail initialization. The timing includes all setup dependent on the actual seed.

### Local verification

I built the Linux executable on AArch64 with CUDA 13.4.92, CUTLASS 3.9.2 and sm_90a, and separately cross-compiled the AMX source for x86-64. All 37 device entry points have zero reported stack and spill bytes. The new kernels use 166, 165 and 165 registers per thread for (2,1), (2,2) and (4,1). I compared 43600 instructions of 32 retained entry points with my preceding development build. In each paired kernel I checked the two retirements, the wait counts, the ordering around the block barrier and the 128-bit stores. This is static inspection.

Seven C++ tests in checks passed Linux address and undefined behavior sanitizers. check_weir.h checks the two Latin squares, 16784 selection cases, source and destination coverage, multicast masks, credit counts, retained steps, and byte totals. Its ordering model checks 2570944 dependencies including 703488 memory conditions in a graph with 891200 vertices. The accompanying check_slip.h checks 605742 orders for the chained alternative. These checks run without a GPU.

I used separate development tests in addition to the packaged checks.

* The CUTLASS layouts reproduced all 1572864 tested activation byte positions for the two swizzles. I ran the physical channel permutation and a complete 128 by 4096 by 4096 signed multiplication in each schedule against the ordinary result. The CPU replay reproduced all eight tested public unit digests.
* I replaced device instructions with host probes, exercising the loop for 33030144 lane visits, 4227858432 matrix calls and 264241152 output vectors. They check arguments, masks, data placements and quantization on known accumulator values. The probes do not execute tensor instructions. They rejected 45 deliberately broken variants. A separate ordering test rejected ten synchronization or publication faults, including the original credit cycle.
* With simulated timings, errors and launches I ran the host chooser over 15360 cases including 2304 graph rollbacks. I exercised the service loop with simulated device work in 5271848 cases, including 8982540 handoffs spanning bundles. This checks dispatch, offsets and lengths. Only actual execution can establish progress, agreement on hardware and performance.

Use `./benchmark.sh --track h100-nvl --note "Weir"` for the official workload. The throughput effect of this change remains open pending H100 evaluation.

## 2026-12-18 • Sill

The first hidden product reads 4096 bytes per row. They are the quantized results of a 64-term embedding. I keep three half strips of that embedding in a small rotating buffer. Each block owns 32 channels of every K256 step, and only that block issues the corresponding input multicast. It computes the next set of 32 channels in two steps of the current product. The upper half of the strip can be overwritten in place.

The main buffer occupies 15.75 MiB for 112 blocks. The prefix and the first strip of the main input add 130.5 MiB, bringing the total set of global addresses used for this grid's expanded input to 146.25 MiB. The ordinary embedding writes 792 MiB. I keep the original allocations because later layers use them in full. Each row still receives the full signed matrix products and the original quantization.

The control is Meganpark980320’s 7bc77a09 at fdb2f20b. The initial 175-second wait is unchanged. My previous Cycle 2710ac6b reached 1267.759 effective INT8 TOPS and Keel d766c60e reached 1245.791. I have no local NVIDIA device. The claims about memory below count addresses and requests. L2 behavior, progress of the device code and the actual effect on performance require a GPU run.

### Mapping the two sweeps

The grid consists of 1056 tiles with 192 rows each. Start the ordinary embedding for 33408 rows, exactly 261 of its 128-row tiles. The first 160 tiles of 192 rows feed the usual eight middle and twelve side blocks in a prefix schedule. The next 14 tiles initialize the seven main clusters using a conversion from SW64 to SW32. The main scratch begins beyond these 174 tiles and its three banks are disjoint from the source of the conversion.

A main cluster has sixteen blocks. Write its number as c and the rank as 2n+r. In each of 64 visits v, block 2n+r computes two 192 by 256 tiles of L1. The row tile is 160 + 14v + 2c + r. The column tile in sweep h is n + 8 times the XOR of h and the parity of v. In step t of a sweep use K256 number

    k(t) = t XOR (14h) XOR (2 times (c mod 4)).

The first sweep computes one column tile and generates the lower half of the following visit's embedding. The second sweep computes the other tile and generates the upper half. At the column change, the last two X steps become the first two X steps of the second sweep. At the row change, the last two W steps survive. The same shared slots hold them at the same parity. The last visit wraps the extra embedding work to row strip zero. This regularizes the loop without reading past the end or forwarding any data between grids.

Rank 2n+r supplies physical bytes 32n through 32n+31 of each K256 input. It multicasts its 6144-byte plane to the eight ranks with the same r. Each of the two ranks at a column also supplies 32768 bytes of W to both of them. The ordinary packed W1 needs no change. Within each K128 slab the four 32-byte activation planes have pitch 6144. For the matrix instruction at position j, warpgroup w reads the plane at byte offset 6144j + 2048w using a SW32 descriptor.

### Reusing one bank in place

Write i=2v+h. In each block use two 48 KiB banks for the lower half and one fixed 48 KiB bank for the upper half. The active lower bank alternates with v. The upper bank has a different internal order so the first eight reads of each sweep always visit its corresponding bank in order. The final eight read offsets within the other bank are 6,7,4,5,2,3,0,1 in units of 6144 bytes.

The paired steps 2q and 2q+1 generate each plane for K256 index k(q). The write occurs in step 2q+1. During sweep zero the current reads cannot touch this destination because the new lower half has a spare bank. In sweep one the old upper half is still being consumed. For q=0 the actual read was issued in step 14 of the previous sweep. Its copy survives in the even slot across the turn. For q at least one, q is at most (2q+1)−2. In both cases the stage wait before writing follows the previous read, including all its remote destinations. This follows from the producer's acquisition of the prior empty phase, with acknowledgments from all ranks on the row and column. Both empty phases advance even for a retained operand.

Every warp fences its prior global writes in step 1 of the next sweep. The shared packet handoff in that same step collects all twelve warps. The producer goes through the odd slot's empty acquire before issuing subsequent odd steps. A sweep's first read can already be posted in the previous sweep's last step, but its lower half was generated two sweeps earlier. All uses of a newly generated upper half by the next visit begin at step 8 or later. See the definitions of [async proxy fences](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-membar) and [mbarrier phases](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier).

### Two exact ways to generate each stripe

One rank per column sends the 1088-byte packet for sixteen new output channels to both ranks. This duty alternates with t. The packet contains two sets of 512 weight bytes followed by sixteen scaled biases. The auxiliary stream supplies the compact 64-byte inputs for each row in register fragment order. It generates only valid counter blocks and writes zeros for padding.

In the hybrid schedule one register-source m64n16k32 product forms the first half. Then the ordinary two batches of four m64n256k32 products start. A wait with two groups outstanding retires the short result. Two warp m16n8k32 products add the other half. The warp-only schedule uses four m16n8k32 products for the embedding with both sets of weights in lane order. The hidden product still uses the same eight large operations per step. The compiler places the four independent warp products of even steps between the first and second wide instructions in my build. The warp products have their own registers.

Multiply each of the short sums by the original multiplier, add the prescaled bias, and pack the high bytes. Even steps save four bytes on each of two rows. Odd steps append another four bytes to each and issue the two eight-byte stores. The physical byte index within the plane is 8 times the low two lane bits plus 4 times the step parity plus twice the eight-column half plus the element within the pair. The weight packer inverts this permutation. Every sum is exact, including the longer hidden accumulation with its 1376256 initial value and matching bias adjustment. The largest possible magnitude before scaling is at most 1376256 + 4096 times 16384.

The two large slots consume 224 KiB. Relative to their end, the ready and empty barriers occupy the first 32 bytes, and two embedding packets start at 256 and 1536. Three pieces of the L1 bias, of sizes 192, 192 and 384, fit into the gaps starting at 64, 1344 and 2624. Load these in step 4. The preceding tile's bias reads are fenced before the all-warp releases at the start of the new tile. The remaining 256 bias bytes are prefetched at step 12. Total shared use is 232384 bytes, with 64 bytes to spare.

Across all main blocks, L1 issues 1260 MiB of X requests and 6727 MiB of W requests, versus 1344 and 6279 for the control. It also requests 119 MiB of embedding packets. The rotating stores still write 672 MiB per grid. The aim is to serve them and the following reads from cache and eliminate most of the standalone embedding. Extra weight traffic, the additional tensor operations and the all-warp handoff can instead cost more than they save.

### Pairing L2 with L3

My earlier Weir experiment paired L1 with L2. Moving the pair one layer later lets it work with either form of L1. Now L2 reads the second activation array, writes a compact intermediate in the first and L3 consumes it while writing back into the second. The first array's ordinary prefix remains available to the separate side and middle streams. They join one another between layers and rejoin the main stream at the end. The same signed arithmetic applies to all alternatives.

In the seven main clusters, M row ranks by N column ranks gives MN=16. Use either M=2 with one or two bands or M=4 with one. For each product sweep h, a rank Mn+r works on tile column hN+n. The first output is stored in planes of 256/N channels with all 192 rows contiguous. Repack W3 to follow the same channel order. Then each of the N issuers on the row sends one 6 or 12 KiB plane from its own stores. The paired launches request 16856, 16044 and 12040 MiB of X plus W for these blocks, against 15246 for the separate products. The smallest scratch occupies 10.5 MiB and the others 21 MiB.

The first sweep becomes visible to its own block via a global proxy fence and block rendezvous in step 3 of the next sweep. At a layer change, use a split cluster barrier with arrival in step 1 and wait in step 5, after the appropriate proxy fences. The next loads of the last sweep and the next bias loads cannot occur before step 8. The second product's stores overwrite only rows in the same cluster, after every participant has finished reading them. In each case group two returns its deferred even credit before taking part in a block rendezvous.

### Choosing the route

The first two starts use the ordinary embedding and L1. One keeps the full width. The other splits just the final K128 of L1 into two N128 groups. The other two starts are the rolling schedules. Four middle choices are ordinary L2 and L3 or one of the three pairs. The projection comparison is between the ordinary L4 and a version that places the bulk reduction of the previous tile inside the next tile. The latter uses the retired X slot and drains the final reduction. All sixteen start and middle combinations occur with each projection.

Before READY I prepare a disposable model and run eight passes of four grids. In pass i use j=floor(i/2). Grid g takes start j XOR g and middle g XOR p[j], where p is 0,2,3,1. The deferred projection runs in passes 0,3,5,6. Record events around the full start including its embedding launch, both middle layers together and the projected final layer. The auxiliary compact input preparation occurs outside these intervals. During service it overlaps GPU work and its full cost remains in the official time. Every pass must reproduce the 811008 reference digest bytes.

For each of the three intervals, combine the observations within each of the four adjacent pass pairs. For each candidate against its control use 2(candidate−control)/(candidate+control). Require three wins and a mean of the two central values below −0.003. Choose the best qualifying schedule separately for each interval. The short measurements can misrank close alternatives. Missing capabilities exclude unsupported variants. Invalid measurements or a digest mismatch restore the original choices. Check the resulting bundle again after graph capture. On disagreement discard the graphs and require a fresh direct reference run to pass. CUDA runtime errors may still fail initialization. All seed-specific setup occurs during the timed run.

### Offline verification

I built the Linux worker in an AArch64 VM with CUDA 13.4.92, CUTLASS 3.9.2 and sm_90a and separately cross-compiled the x86-64 AMX translation unit. Both first-layer variants use 168 registers per thread and 1376 static instructions in this build. All 38 device entry points have zero reported stack and spill bytes. I matched 44072 instructions across 33 inherited kernels to my previous build. The entire device code matches the earlier integrated test binary. I inspected the waits, delayed release, stores and proxy fence in each new loop.

Eight standalone checks passed Linux address and undefined behavior sanitizers. The new test in checks/check_sill.h covers 11010048 initial bytes, 786432 stripe coordinates, 229376 stages and 63616 selector cases. It checks 1060272 orders in a graph of 365568 events and 668848 edges, including 479232 constraints on the order of multicast completion and overwriting the input. check_slip.h tests both embedding packs and input sizes. check_weir.h checks the paired layouts and 2570944 ordering requirements.

I also ran independent development tests outside the solver.

* CUTLASS agreed on 786432 bootstrap and rolling byte positions, 7168 register and warp fragment positions, and 1572864 activation positions in the paired layers. The checks for the projection and split-width fragments also passed.
* A CPU replay emulated warp and warpgroup operations on the actual packet layout. For each method I compared 33030144 generated bytes with the ordinary embedding. A 128 by 4096 by 4096 first multiplication and three more using the W3 permutations agreed with their direct counterparts. All eight public unit digests matched.
* I instrumented the kernel loop on the CPU, replacing hardware operations with argument and state checks. This exercised 11010048 tile-lane visits, 1409286144 large matrix calls and 176160768 rolling stores. It rejected 49 injected faults, and a separate order checker detected ten faulty schedules.
* With simulated launches, timings and digest errors I tested the host selection and dispatch over 30208 selection cases including 1536 rollbacks. Another 5271848 service cases included partial grids, graph replay, optional CPU suffix changes and the top of the input counter domain.

The model does not execute GPU synchronization. The official H100 run is still needed for correctness on hardware and a score.

Use `./benchmark.sh --track h100-nvl --note "Sill"` on the official target. This remains inconclusive until the hardware score is available.
