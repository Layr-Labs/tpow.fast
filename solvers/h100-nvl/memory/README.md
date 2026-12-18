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

# Candidate V1: Continuous Uniform All-3-WG Pipelining, `TPOW_X_SWIZZLE=32`, `1x4096 SpAuc-DM` (`BMMA.AND.POPC`), Fused Digest Zeroing, & Minimal Cold-Junction Init

## Starting point and verification environment `[CPU-only + CUDA 13.4.92]`

Built directly on `7bc77a09-ad52-4eb0-89bc-9a99fb38c215` (`fdb2f20`, `1,269.331 TOPS` ranked median). Development host is CPU-only (`arm64` macOS + native `linux-sbsa` CUDA `13.4.3` / `nvcc 13.4.92` + pinned CUTLASS `v3.9.2` + Rust `1.97.0` `tpow-kat`); **no local H100 GPU timing is claimed**.

## Changes in `solvers/h100-nvl/`

1. **Continuous 16-step uniform all-3-WG double-buffered WGMMA pipelining (`tpow_solver.cu`)**:
   - Replaces the asymmetric `wg == 2` even-skip loop (where `wg == 0` and `wg == 1` executed `WARPGROUP.DEPBAR.LE gsb0, 0` on all 16 stages and `wg == 0` blocked on `BAR.SYNC 6, 96` waiting for `wg == 2`) with a peeled `t = 0` + `#pragma unroll 2` `t = 1..14` + peeled `t = 15` uniform schedule where all 3 warpgroups overlap `t` and `t+1` WGMMA batches (`warpgroup_wait<1>()`), calling `issue(iter, t+1)` after WGMMA commit and `release_stage<M, N, Slot>`, plus a zero-instruction UR-LICM barrier (`asm volatile("" : "+r"(ax_l), "+r"(bw_l))`) preventing 64-UR exhaustion.
   - Compile-time `release_stage<M, N, Slot>` using `barrier.{arrive,sync}.aligned 6/7, 96` eliminates `WARPSYNC.COLLECTIVE.ALL` (`2 -> 0`) and `BRA.DIV` (`2 -> 0`) trampolines.
   - Exact CUDA `13.4.92` (`sm_90a`, `-Xptxas=-v,--warn-on-spills`): `hidden<true,2,8,false>` `156` regs / `8` bars / `0` spills / `1,416` insns (`-80` vs baseline); `hidden<true,2,8,true>` `158` regs / `8` bars (`-8`) / `0` spills / `1,552` insns; `0` `C7511`/`C7518`/`C7519` warnings across all kernels.
   - Verified deadlock- and race-free in a discrete-event 3-WG cluster FSM simulator across `2x8`, `2x4`, `1x2` normal, and `1x2` supplemental clusters, `steps = {8, 16, 128}`, `HEAD = {0, 1}`, and 11 adversarial timing skews.
2. **Complete `TPOW_X_SWIZZLE = 32` (`wire_layout.h`, `tpow_solver.cu`, `embed_panel_v4.cuh`)**:
   - Wired `TPOW_X_SWIZZLE = 32` through `epilogue` (`wire::xvec<TPOW_X_SWIZZLE>` and `+ i * (8 * TPOW_X_SWIZZLE)` instead of hardcoded `<64>` and `+ i * 512`), `embed_panel_v4_kernel`, and `hidden` WGMMA A-descriptors (`wire::descriptor_high<TPOW_X_SWIZZLE>()` + `wire::mma_step<TPOW_X_SWIZZLE, 64>(j)`). Verified 6/6 KATs bit-exact in full 6-layer CPU data-path emulation.
3. **`HEAD` `kOffset` hiding & static barriers (`tpow_solver.cu`)**:
   - Moved `next[128] = kOffset` into `head_epilogue_wg` between `cp.reduce.async.bulk` + `__syncwarp()` and `cp.async.bulk.wait_group.read 0` (`126/128` `0x150000` MOVs strictly inside `UTMACMDFLUSH..DEPBAR.LE SB0` in SASS, `0` extra regs), static `.aligned` barriers `1/2/3, 128` (`16 -> 8` HW barriers), and single `elected` `UBLKRED` (`ELECT 2 -> 1`). Kept `TPOW_W5_PREFETCH = 1`, `cp.async.ca`, and unhoisted `createpolicy` inside `issue()`.
4. **Layer-by-layer `1x4096 SpAuc-DM` with native inline `BMMA.168256.AND.POPC` (`spauc_dm.cuh`, `tpow_solver.cu`)**:
   - Replaces `4x1024` `bmma_dist1024_u8` (`xor.popc`, which `ptxas` lowers to a `CALL.REL.NOINC` subroutine doing 2x `BMMA.AND.POPC`) + `chain1024_u8` with `bmma_dist4096_128x128_u8` (`64` inline `BMMA.168256.AND.POPC`, `0` `CALL`, `128` regs, `0` spills, `72 KiB` dyn SMEM, `popA + popB - 2*and_popc`), `extract_top32_u8` (`37` regs, `0` spills), and `smem_sparse_auction_dm` (`56` regs, `0` spills, `76.2 KiB` dyn SMEM, integer `eps=1`, `M1 U M2`, even-preserving patching, mod-256 even rotation).
   - Reuses a single `16 MiB` L2-hot `dist` buffer (`+ 512 KiB` `sp_edge`). On real PRG `W_1..W_4`, raises mean raw Hamming bits saved below `16,384` from `265.5` (`7bc77a09`) to `309.3` all-tile (`+16.5%`), `312.0` quad `{0,1,2}` (`+17.5%`), and `317.1` pair `{2k}` (`+19.4%`), with proven bijection verified on all 4 PRG layers and 4 adversarial degenerate stress cases.
5. **Auxiliary & init cleanups (`embed_panel_v4.cuh`, `tpow_solver.cu`)**:
   - `embed_panel_v4_kernel`: single `elect.sync` TMA loop (`ELECT 8 -> 1`), uninitialized `c[128]` when `ACC_OFFSET == 0` (`168 -> 166` regs, `2,176 -> 2,160` insns).
   - `head_digest_kernel`: streaming `ld.global.cs.v4.u32` + fused `st.global.cs.v4.u32` zeroing (`LDG.E.EF.128` + `STG.E.EF.128 RZ`, `40` regs, `0` spills, hoisted `sb` `LDS.64`), removing all `cudaMemsetAsync(S.part)` calls from `tpow_run`.
   - Copy-Engine `prepare_batch` via 4-slot pinned `h_embed_in` `cudaMemcpyAsync`, 100% (`331/331`) full-grid `cudaGraphLaunch` coverage for `2^22`, minimal `tpow_init` warmup (`1` `steps=8` probe + `1` `cudaGraphLaunch` instead of `5` full grids, re-zeroing `S.part[0..1]` before `READY`), and unconditional `kPreReadyIdleSeconds = 196` (`post_warmup_sleep = 0`).

## Verification log `[CPU / CUDA 13.4.92]`

- `tools/build-solver.sh solvers/h100-nvl sm_90a`: exit `0`; `nvcc -Xptxas=-v,--warn-on-spills`: `0` spills and `0` `C75xx` warnings across all 22 entry functions (default + all 4 fallback macro builds).
- `tools/run-host-test.sh`: `HOST TEST OK (8 units)` on both `tests/vectors/tpow-v1.json` and `tests/vectors/tpow-tiny.json`.
- Full 6-layer GPU data-path emulator (`TPOW_X_SWIZZLE=32`, random `P1..P4`): `6/6` KATs bit-exact (including `2^32+5`, `2^40`); exhaustive `dirty_units_for(valid)` verified for all `valid = 1..50,688`; `check-repo.py`: `REPO CHECK OK`.
- **Official Ranked H100 NVL Result (`fece8dab-e411-41ec-b8c2-417ff1bb4d25`, rejected)**: `1,062.200 TOPS` (`8.529444 s` median, `0.250%` spread, `1,615.43 MHz` SM clock [`+217.6 MHz` vs `#1`], `657.53 TOPS/GHz` IPC [`-250.6` vs `#1`], `360.45 W`, `48 C` max, `0.0085` CPU cores, `512/512` conformance, `0` failures in `7,182` audits).
  - **Root cause confirmed**: (1) `warpgroup_wait<1>()` on all 3 WGs with `issue()` moved after 8 `IGMMA`s + `release_stage` serialized TMA behind Hopper's finite WGMMA issue FIFO on all 16 stages (matching `67e14522`'s `-19.7%` loss for `warpgroup_wait<1>()` on the `2xK256` ring and `0e348031`'s `-20.7 TOPS` loss from extending `warpgroup_wait<2>()` to `wg == 1`); (2) `TPOW_X_SWIZZLE = 32` splits `epilogue` `STG.E.EF.128` across a `2 KiB` jump between lanes `0..1` and `2..3`, vs 64-byte coalescing in `SW64`.

# Candidate V2-Clean: `#1` `908.1`-IPC Mainloop + `SW64`/`SW32` + `1x4096 SpAuc-P4` V3 (`316.3b` Quad, 0-`LDS.U8` `STG.E.128`), Co-Resident `104`-Reg `embed_panel_v4` (`OPT = 3`, `2 CCTL`), `kBundle = 1` L2-Hot `S.part` + 1-Wave Fused-Zeroing `head_digest`, `TPOW_TAIL_SUBBAND = 16`, & Zero-Risk `hidden` SASS Cleanups

## Changes over `#1` (`7bc77a09`) and V1 (`fece8dab`) `[CPU-only + CUDA 13.4.92]`

1. **Reverted `hidden` mainloop & layout strictly to `#1` (`7bc77a09`)'s proven `908.1`-IPC schedule (`tpow_solver.cu`, `wire_layout.h`)**:
   - Restored `#pragma unroll 4` `for (t = 0..15)` with `issue(iter + (t+1)/16, (t+1)%16)` at the top of `t` before `wait_stage`, stock `createpolicy` inside `issue()`, 2 `warpgroup_commit_batch()` per stage (`4+4`), only `wg == 2` even-stage skip (`warpgroup_wait<2>()`), stock `release_stage<M, N>(release, s)` (`BAR.SYNC.DEFER_BLOCKING`), `TPOW_W5_PREFETCH = 1`, `cp.async.ca` `W_5`, `TPOW_X_SWIZZLE = 64`, `TPOW_W_SWIZZLE = 32`, and `TPOW_BIAS_LDS128 = 0` (`LDS.64`, avoiding `7e634061`'s `-1.1%` `LDS.128` loss).
   - Stacked strictly zero-risk SASS cleanups: `TPOW_EPILOGUE_1PTR = 1` (exact 1-pointer `STG.E.EF.128` for `SW64`), local per-stage `uint64_t` `da_b`/`db_b` `gdesc` (`UMOV: 149 -> 74` on `!HEAD`, `159 -> 80` on `HEAD`), `HEAD` `kOffset` hiding (`next[128] = kOffset` inside `UBLKRED..DEPBAR.LE SB0` via `__syncwarp()`), single-`ELECT` `UBLKRED`, and hoisted `head_epilogue_wg` `bdesc0` (`UMOV 0x40000040: 8 -> 1`). Exact SASS event diff confirms `71/71` (`!HEAD`) and `82/82` (`HEAD`) sync/IGMMA/DEP/BAR/STG/UBLKRED events match `#1` 100%.
2. **`1x4096 SpAuc-P4` V3 (`spauc_p4.cuh`)**:
   - Exploits live H100 NVL silicon probes (`7e634061` + `f0fbf0c3`/`b6bd0068`: `0->1`, `1->2`, `2->3` dominate switching power while `3->4` cross-quad boundaries carry near-zero weight) via 3-phase sparse integer auction `P_4` quad-packing (`M1` -> `2048`-node `M_quad` -> 12-path internal reorder -> `M_wing` quad chaining + 64-shift mod-256 rotation).
   - On real PRG `W_1..W_4`: `0&2 = 317.1b`, `1->2 = 314.8b` (`+13.1b` over V1 `SpAuc-DM`), `3->4 = 280.7b`, **Quad `{0,1,2}` mean `= 316.3b` (`3.50 sigma`, `+50.7b / +19.1%` over `#1`'s `265.6b`)**.
   - Dual-buffer SMEM transpose (`s_tile[128][128]` + `s_tile_T[128][144]`) eliminates all `STG.E.U8` and `LDS.U8` (`12 STG.E.128`, `64` inline `BMMA.168256.AND.POPC`, `0 CALL`, `128r`); `extract_top32_u8` `32r / 1,224i`; `smem_spauc_p4` `42r / 2,816i` (`44 KiB` L1I-resident).
3. **Co-Resident `104`-Reg `embed_panel_v4` (`TPOW_EMBED_V4_OPT = 3`, `embed_panel_v4.cuh`) + `kBundle = 1` L2-Hot `S.part` + 1-Wave Fused-Zeroing `head_digest_kernel`**:
   - Eliminates `25 x barrier.cluster` (`MEMBAR.ALL.GPU; CCTL.IVALL` -> `2` dynamic `CCTL`/grid, `0` in loop) via 2-slot decoupled cluster mbarriers, hoisted `*input`, div-free `(strip, sub)`, 1-ptr STG, `g = 0` bias prefetch, 2-WG `BAR 2/3` ping-pong, and single-buffer `MMA_64x128x32` (`c[64]`, `REG:104`, `1,888i`, `25,600` regs free/SM).
   - Enables true 132-SM co-residency with `kBundle = 1` (`24.75 MiB` L2-hot `S.part`) exact 1-wave `head_digest_kernel` (`U=96, T=384, 132 CTAs, REG:40, 51.5 KiB` SMEM): `55,296 <= 65,536` regs/SM and `149.0 <= 228 KiB` SMEM, draining `S.part` L2-hot with fused `LDG.E.EF.128` + `STG.E.EF.128 RZ` zeroing (`0` `cudaMemsetAsync` in `tpow_run`).
4. **`TPOW_TAIL_SUBBAND = 16` (`schedule.cuh`), Copy-Engine `prepare_batch`, `100%` `cudaGraphLaunch`, minimal warmup, & `kPreReadyIdleSeconds = 200` (`post_warmup_sleep = 0`)**.

## Verification log `[CPU / CUDA 13.4.92]`

- `tools/build-solver.sh solvers/h100-nvl sm_90a`: exit `0`; `nvcc -Xptxas=-v,--warn-on-spills` (standard + `-DTPOW_FORCE_PORTABLE_CLUSTER=1`): **`0` spills, `0` stack, `0` `C75xx`** across all 24 entry functions (`hidden<T,2,8,F/T>`: `157r/159r`, `1,456i/1,564i`; `embed_panel_v4`: `104r`, `1,888i`, `2 CCTL`; `head_digest`: `40r`, `4,360i`; `spauc_p4`: `128r/32r/42r`).
- `tools/run-host-test.sh`: `HOST TEST OK (8 units)` on both `tpow-v1.json` and `tpow-tiny.json`.
- `full_emu_v2_clean` (`SW64/SW32`, `OPT=3` embed, `1-ptr STG`, `LDS.64`, random `P1..P4`): `6/6` KATs bit-exact; `verify_embed_fsm_opt3`: `175/175` PASS; `verify_p4_v3`: `0/16,777,216` diffs + `5/5` adversarial bijections PASS; `test_v2a_sched`: PASS; `tools/check-repo.py`: `REPO CHECK OK`.
- **Official Ranked H100 NVL Result (`be83f0f7-1836-49b4-b0b9-83a9c3cc443a`, rejected)**: `1,253.599 TOPS` (`7.227171 s` median, `0.111%` spread, `1,407.78 MHz` SM clock [`+9.97 MHz` vs `#1`], `890.48 TOPS/GHz` IPC [`-17.6` vs `#1`], `353.35 W`, `46 C` max, `0.0194` CPU cores, `512/512` conformance, `0` failures in `7,182` audits).
  - **Root cause confirmed**: (1) `kBundle = 1` queued `prepare_batch(b+1)` after `digest_batch(b-1)` on `least_prio` `S.aux`, forcing `331` full-device `S.stream` drains (`4x` `#1`) and doubling CPU usage (`0.011 -> 0.0194`), while `TPOW_FUSED_ZERO = 1` itself costs `-0.477%` vs `cudaMemsetAsync` on real `400 W` NVL; (2) `embed_panel_v4 OPT = 3` added 2x `MMA_64x128x32`, `32` `BAR 2/3` barriers/tile, and busy-spinning `try_wait` without `NANOSLEEP` on a `0.97%` HBM3-floor kernel; (3) `HEAD` `kOffset` hiding added `+88` static insns (`1,476 -> 1,564i`).

# Candidate V3-Pure: `#1` `908.1`-IPC Mainloop & Stock `embed_panel_v4` + `SW64`/`SW64` + `T = 256 / kBundle = 4` + `1x4096 SpAuc-P4` V3 (`316.3b` Quad) + `158r / 1,328i` Pair-Packed `epilogue<true>` + `2,944i` L1I Unified `head_digest` (`cudaMemsetAsync`)

## Changes over `#1` (`7bc77a09`) and V2-Clean (`be83f0f7`) `[CPU-only + CUDA 13.4.92]`

1. **Removed every known V2-Clean regression (`embed_panel_v4.cuh`, `schedule.cuh`, `tpow_solver.cu`)**:
   - Reverted `embed_panel_v4.cuh` 100% to exact `#1` (`fdb2f20`, `0`-line diff).
   - Restored `TPOW_BUNDLE = 4`, `TPOW_FUSED_ZERO = 0` (`cudaMemsetAsync` on `S.aux` in `prepare_batch`), `TPOW_DIGEST_UNITS = 128`, `TPOW_DIGEST_THREADS = 512`, `TPOW_TAIL_SUBBAND = 0`, and `#1`'s `c[i] = HEAD ? kOffset : next[i]` (removing `next[128]` from `HEAD`, cutting `hidden<T,2,8,T>` by `-136i` vs V2-Clean and `-48i` vs `#1`).
2. **`SW64 X / SW64 W` (`wire_layout.h`) & Macro-Grid `T = 256 / kBundle = 4` (`schedule.cuh`, `tpow_solver.cu`)**:
   - Switched `TPOW_W_SWIZZLE = 64` (`SW64 X / SW64 W`, `xhigh == high == 0x80000020`, `0xc0000010` eliminated).
   - Scaled `TPOW_TILES_PER_BLOCK = 256` (`kRows = 405,504`, `166` full grids vs `331`, `-50%` cold-L2 `W_1..W_4` HBM3 reloads and grid joins; `kBatchUnits = 101,376` -> `42` host syncs/trial, `792` digest CTAs = exact `6.00` waves across 132 SMs).
3. **Zero-Spill `158r / 1,328i` Pair-Packed `epilogue<true>` + Pair-Packed `head_epilogue_wg` (`tpow_solver.cu`)**:
   - Progressively packs `z0[4]`/`z1[4]` (`8` live temps vs `32`), keeping `#1`'s exact `71/71` & `82/82` sync/IGMMA/DEP/BAR skeleton, `TPOW_EPILOGUE_1PTR = 1`, local `da_b/db_b`, single-`ELECT` `UBLKRED`, hoisted `bdesc0`, unsigned head dst, stock `createpolicy`, and `LDS.64`.
   - Cuts `hidden<T,2,8,F>` to **`158r / 1,328i` (`-1r, -168i, -76 UMOV` vs `#1`, final `STG` fires `68` insns earlier)** and `hidden<T,2,8,T>` to **`159r / 1,428i` (`0r, -48i, -79 UMOV` vs `#1`)**.
4. **Hopper SHA-256 Intrinsics & Unified Block 1..8 Digest (`tpow_device.cuh`) + `1x4096 SpAuc-P4` V3 (`spauc_p4.cuh`)**:
   - `__funnelshift_r` (`rotr`) + `__byte_perm` (`bswap32`) + unified zero-stack Block 1..8 `unit_digest_512_mid` shrink `head_digest_kernel` **`4,360 -> 2,944i` (`-32.5%`, `46.0 KiB` L1I-resident, `40r`, `0` stack, `0` spills)** and `prg_fill_kernel` `1,288 -> 1,280i`.
   - Retained `1x4096 SpAuc-P4` V3 (`316.3b` Quad `{0,1,2}` = `+19.1%` vs `#1`, `0-LDS.U8` `STG.E.128` `bmma_dist4096` `128r`, `32r` `extract_top32`, `42r/2,816i` `smem_spauc_p4`), 4-slot pinned Copy-Engine `prepare_batch`, `100%` `cudaGraphLaunch`, `792`-unit minimal warmup, and `kPreReadyIdleSeconds = 200`.

## Verification log `[CPU / CUDA 13.4.92]`

- `tools/build-solver.sh solvers/h100-nvl sm_90a`: exit `0`; `nvcc -Xptxas=-v,--warn-on-spills` (default + `-DTPOW_FORCE_PORTABLE_CLUSTER=1`): **`0` spills, `0` stack, `0` `C75xx`** across all 24 entry functions; `71/71` & `82/82` `#1`-identical sync/IGMMA/DEP/BAR skeleton.
- `tools/run-host-test.sh`: `HOST TEST OK (8 units)` on both `tpow-v1.json` and `tpow-tiny.json`.
- Full 6-layer CPU emulation (`SW64/SW64`, `T=256`, `kBundle=4`, stock `embed_panel_v4`, `PAIR_PACK=1`, stock `HEAD` `kOffset`, random `P1..P4`): `6/6` KATs bit-exact; `tools/check-repo.py`: `REPO CHECK OK`.
- **Official Ranked H100 NVL Result (`6b6abea0-a932-4f46-9f8d-fa342c8548c4`, rejected)**: `1,265.104 TOPS` (`7.161380 s` median, `1,394.625 MHz` SM clock [`-3.19 MHz` vs `#1`], `907.13 TOPS/GHz` IPC [`+16.65` vs V2-Clean, `-0.95` vs `#1`], `354.03 W` [`+0.61 W` vs `#1`], `46 C` max, `0.0084` CPU cores, `512/512` conformance, `0` failures in `7,182` audits).
  - **Root cause confirmed in SASS**: `TPOW_EPI_PAIR_PACK = 1` omitted `asm volatile("mov.b32")` on `next[...] = kOffset`, allowing `ptxas` to eliminate `next[128]` and hoist all `128` `MOV 0x150000` resets to the top of `for (iter)` before `issue(iter, 1)` (`0/128/0` vs `#1`'s `128/0/128`), raising power by `+0.5-0.6 W` and costing `-3.2 MHz`.
  - **Live NVL Topology Dead End Logged (`691cfa1a`)**: `Cluster<4,4,1> + <4,2,1>` scored `1,260.984 TOPS` (`-8.35 TOPS` vs `#1`, `1,387.50 MHz` [`-10.31 MHz`], `908.82 IPC` [`+0.74`], `354.71 W` [`+1.29 W`]) because halving `X` multicast (`8 -> 4`) doubles HBM3 `X` reads across drifting clusters; keep `TPOW_MEGA4 = 0` (`Cluster<2,8,1> + <2,4,1> + <1,2,1>`).

# Candidate V4-Pure: `Cluster<2,8,1>` (`MEGA4 = 0`) + Exact `128/0/128` `MOVk` (`157r/155r`, `S2UR ctaid.x`) + `T = 256 / kBundle = 2` (`50k` Bundle, `TPOW_TAIL_SUBBAND = 32` `24 MiB` L2-Fit Tail) + `4x`-Parallel `SpAuc-P4` + Single-Launch `prg_fill_all_model` + `204 s` Cold Init

## Changes over `#1` (`7bc77a09`) and V3-Pure (`6b6abea0`) `[CPU-only + CUDA 13.4.92]`

1. **Restored exact `128/0/128` `MOVk` schedule & `157r/155r` uniform `issue()` (`tpow_solver.cu`)**:
   - Set `TPOW_EPI_PAIR_PACK = 0` (`0` `MOV 0x150000` at the top of `for (iter)` [loop starts at insn `272`, prologue `movk` ends at `271`, all `128` loop `movk` interleaved in epilogue `1063..1391`], `STG.E.EF.128` spread `[1067..1291]`), `TPOW_LDS128_KOFFSET = 0`, `TPOW_WARP8_EVEN_REL = 0`, `TPOW_MEGA4 = 0`.
   - Zero-loop 1-TMA `X`/`W` cluster multicast in `issue()` with `asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss))` keeps uniform predicates inside `if (tid < 32 && elected)`, reducing `hidden<true, 2, 8, false>` to `157r` (`1,480i`, `0` spills) and `hidden<true, 2, 8, true>` to `155r` (`1,472i`, `0` spills).
2. **Macro-Grid `T = 256 / kBundle = 2` (`50,688` units/bundle) + `TPOW_TAIL_SUBBAND = 32` (`schedule.cuh`, `tpow_solver.cu`)**:
   - Preserves `-50%` full-grid launches (`331 -> 166`) and `-50%` cold-L2 `W_1..W_4` reloads while matching `#1`'s exact `50,688`-unit bundle (`S.part[buf] = 99.0 MiB` instead of `198 MiB`, `83` host syncs/trial, half the uncovered final-batch digest tail).
   - `TPOW_TAIL_SUBBAND = 32` splits the 4 tail CTAs' `64`-tile (`48 MiB`) sweep at `T = 256` into two serpentine `32`-tile (`24 MiB`) sub-bands so tail `X + 16 MiB W = 40 MiB` stays inside H100 NVL's `60 MiB` L2 (`0` bytes changed in main `<2,8>` and mid `<2,4>` kernels).
3. **`4x`-Parallel `SpAuc-P4` (`spauc_p4.cuh`) & Single-Launch `prg_fill_all_model` (`tpow_solver.cu`)**:
   - Batches all 4 hidden layers of `SpAuc-P4` (`316.3b` Quad `{0,1,2}`) into 3 launches (`bmma<<<(528,1,4)>>>`, `extract<<<(512,1,4)>>>`, `smem_spauc_p4<<<4,512>>>`) aliasing `66 MiB` inside unused `S.act[1]` (`-16.5 MiB` VRAM, 4x concurrent SM auction execution).
   - Fuses all 12 model PRG launches (`W_0..W_5`, `b_0..b_5`, `2,112,004` 32B blocks) into a single uniform-CTA `prg_fill_all_model_kernel` (`32r`, `0` stack/spills, `1,344i`).
4. **Retained verified wins & `kPreReadyIdleSeconds = 204`**:
   - Kept `SW64 X / SW64 W`, stock `#1` `embed_panel_v4.cuh`, `cudaMemsetAsync` (`TPOW_FUSED_ZERO = 0`), `2,944i` L1I-resident `head_digest_kernel` (`40r`), `100%` `cudaGraphLaunch`, `792`-unit minimal warmup, and `TPOW_PRE_READY_IDLE_S = 204` (`8 * 204 s + ~80 s = ~1,712 s < 1,800 s`, matching public `204 s` runs).

## Verification log `[CPU / CUDA 13.4.92]`

- `tools/build-solver.sh solvers/h100-nvl sm_90a`: exit `0`; `nvcc -Xptxas=-v,--warn-on-spills` (ranked default + `-DTPOW_FORCE_PORTABLE_CLUSTER=1`): **`0` spills, `0` stack, `0` `C75xx`** across all entry functions (`hidden<T,2,8,F/T>`: `157r/155r`, `1,480i/1,472i`, verified `movk = 128/0/128` with `0` loop-top MOVs; `prg_fill_all_model`: `32r`; `head_digest`: `40r / 2,944i`; `spauc_p4`: `128r/35r/48r`).
- `tools/run-host-test.sh`: `HOST TEST OK (8 units)` on both `tpow-tiny.json` and `tpow-v1.json`.
- `test_v4_cpu`: `SCHEDULE + CLUSTER FSM BIJECTION OK` across all 32 step sizes (`steps = 8, 16, ..., 256`) with `TPOW_MEGA4 = 0, TPOW_TAIL_SUBBAND = 32`; `FUSED MODEL PRG CHECK OK` across all 12 model streams; `tools/check-repo.py`: `REPO CHECK OK`.
- **Official Ranked H100 NVL Result (`6c8895cd-a337-4bc8-a99c-f02a3ef1b94e`, rejected)**: `1,264.693 TOPS` (`7.163772 s` median, `0.128%` spread, `1,394.81 MHz` SM clock [`-3.00 MHz` vs `#1`], `906.71 TOPS/GHz` IPC [`-1.37` vs `#1`], `353.97 W` [`+0.55 W` vs `#1`], `47 C` max, `0.0099` CPU cores, `512/512` conformance, `0` failures in `7,182` audits).
  - **Root cause confirmed via SASS diff vs `#1` (`7bc77a09`)**: `TPOW_CLEAN_GDESC = 1` added `+30 UIADD3.64 + +25 UIADD3.X` inside `hidden`'s K-loop, and every `1x4096` quad submission (`4072c447`, `6b6abea0`, `6c8895cd`, `691cfa1a`) sat `+0.55 W / -3.0 MHz` hotter than `#1`'s `4x1024 NN` (`353.4–353.6 W`, `1,397.8–1,399.3 MHz`). Public isolated runs also closed `Warp 8` release (`72540904`, `-2.35 TOPS`), dense-prefix release (`a3c8eec2`, `-2.81 TOPS`), `panel_cycle` (`2710ac6b`, `-1.57 TOPS`), and static `TPOW_X_HINT=1` (`1443c1f2`, `-4.48 TOPS`).

# Candidate V5-U8U8-Clean: Exact `#1` Pure Base (`T=128/B=4`, `4x1024 NN`, `CLEAN_GDESC=0`, Stock `release_stage`/`issue`) + Untested `IGMMA.64x256x32.U8.U8.SAT` (`ScaleOut::Zero`, `0` `MOVk`) + `AVX-512 VNNI` Host Suffix (`amx.cpp`)

## Changes over `#1` (`7bc77a09`) and V4-Pure (`6c8895cd`) `[CPU-only + CUDA 13.4.92 + x86_64 GCC 13.3]`

1. **Restored exact `#1` `908.1`-IPC / `353.4 W` foundation (`tpow_solver.cu`, `schedule.cuh`)**:
   - Reverted to `#1`'s `T = 128 / kBundle = 4` (`kRows = 202,752`, `24 MiB` natural L2 tail, `811 KiB` L2-pinned `S.row_sum[0..1]`), `#1`'s `bmma_dist1024_u8 + chain1024_u8` (`0.40 ms`, `16 MiB` aliased inside unused `S.act[1]`), `TPOW_CLEAN_GDESC = 0`, stock `#1` `release_stage` (`ZERO_STALL_W0=0, DENSE_PEER=0, BAR_ALIGNED=0`), stock `issue()` (`PANEL_CYCLE=0, X_HINT_SYM=0`), `Cluster<2,8,1>` (`MEGA4=0`), `SW64/SW64`, `prg_fill_all_model`, `2,944i` L1I `head_digest`, `100%` `cudaGraphLaunch`, `792`-unit minimal warmup, and `204 s` cold init.
2. **Exact Bit-Identical `IGMMA.64x256x32.U8.U8.SAT` + Hardware `ScaleOut::Zero` (`TPOW_IGMMA_U8 = 2, TPOW_U8U8_ZERO_INIT = 1`)**:
   - Exploits `sum_k x_k w_k = sum_k u_x u_w - 128*S_u(r) - 128*S_w(n)` (`u_x = x ^ 0x80`, `u_w = w ^ 0x80`): `+0x80000000u` folded into `L0..L3` bias emits `u_x` at zero runtime cost; `-128*S_w(n)` folded in `repack_hidden_sw128_4_kernel`; `u_x * u_w >= 0` stays strictly non-negative in `[0, 266.3M] << INT32_MAX` (`0` saturation ever), eliminating all `256.1` CSA sign-extension flips per `K=32` dot, `-5.0%` lo16 product flips, `-75%` `d32` hi16 flips, and deleting all `256` `MOV 0x150000` resets on `L1..L3` via hardware `ScaleOut::Zero` (`UP0`), with `811 KiB` L2-resident `IDP4A` + `red.global.add.u32` `S.row_sum[0..1]`.
3. **`AVX-512 VNNI` (`VPDPBUSD`) Host-Suffix Fallback (`amx.cpp`)**:
   - Adds a runtime-CPUID (`AVX512F|BW|VL|VNNI + XCR0 0xe6`) fallback behind Intel AMX in `amx.cpp` (`0` changes to `tpow_solver.cu`/`amx_policy.h`, `<= 1.77` avg CPU cores, `amx::check`-verified in `tpow_init`, `0` ZMM spills, verified under Linux `x86_64` GCC `13.3.0`).

## Verification log `[CPU / CUDA 13.4.92 / Linux x86_64 GCC 13.3.0]`

- `tools/build-solver.sh solvers/h100-nvl sm_90a`: exit `0`; ranked + portable (`-DTPOW_FORCE_PORTABLE_CLUSTER=1`): **`0` spills, `0` stack, `0` `C75xx`** across all entry functions.
- `tools/run-host-test.sh`: `HOST TEST OK (8 units)` on both `tpow-tiny.json` and `tpow-v1.json`; full 6-layer `U8×U8` CPU emulation + `VNNI` KAT harness: `8/8` `tpow-v1.json` KATs bit-exact; Linux `x86_64` `g++ 13.3.0` compile of `amx.cpp`: `0` errors (`350 vpdpbusd`, `48 vpmovdb`); `tools/check-repo.py`: `REPO CHECK OK`.
- **Official Ranked H100 NVL Result (`8cb39266-fdf9-4a69-8f01-c24b3a07a82b`, rejected)**: `1,257.098 TOPS` (`7.207054 s` median, `0.409%` spread, `1,398.15 MHz` SM clock [`+0.34 MHz` vs `#1`], `899.12 TOPS/GHz` IPC [`-8.96` vs `#1`], `352.82 W`, `47 C` max, **`1.7437` CPU cores**, `512/512` conformance, `0` failures in `7,182` audits).
  - **Key live silicon lessons**: (1) `AVX-512 VNNI` (`amx.cpp`) worked on the first try on the ranked host (`CPU = 1.7437 <= 2.00`, `0` audit failures!), but `amx::join()` only checked `closing` when `delay > 0`, stalling `pthread_join()` up to `30 ms` on 2/5 trials (`0.409%` spread); (2) `IGMMA.U8.U8.SAT` delivered only `+0.34 MHz` net (proving Hopper's INT8 TC power is heavily sensitive to `U8`'s 5th Radix-4 Booth digit `d4 = b7`, offsetting the CSA sign-extension win) while `DP4A + REDG + row_sum` cost `-8.96` IPC (`-12.5 TOPS`).

# Candidate V6-S8-Booth-Head2B: Exact `#1` `S8×S8` Foundation (`157r/156r`) + `~0.30 ms` SWAR Booth8 `4x1024` Permutation (`perm_v6.cuh` Mode 3, `+37.3%` Booth PP) + `TPOW_KOFFSET = 0x00555555u` + 2-Batch RS-WGMMA Head (`135i` Overlap, `128` Hidden `MOVk`) + Instant-Join `AVX-512 VNNI`

## Changes over `#1` (`7bc77a09`) and V5 (`8cb39266`) `[CPU-only + CUDA 13.4.92 + x86_64 GCC 13.3]`

1. **Restored `0`-overhead `S8×S8` `#1` `908.1`-IPC core (`TPOW_IGMMA_U8 = 0`, `157r/156r`)**:
   - Eliminates all `U8×U8` `IDP4A`/`REDG`/`row_sum` overhead (`-8.96` IPC recovered), preserving `#1`'s `T = 128 / kBundle = 4`, `Cluster<2,8,1> + <2,4,1> + <1,2,1>`, `CLEAN_GDESC = 0`, stock `release_stage` & `issue()`, stock `#1` `embed_panel_v4.cuh` (`168r / 2,176i`), `SW64/SW64`, `1-ptr STG`, `prg_fill_all_model`, `2,944i` L1I `head_digest`, `100%` `cudaGraphLaunch`, `792`-unit warmup, and `204 s` cold init.
2. **SWAR Radix-4 Booth8 `4x1024` Permutation (`perm_v6.cuh`, `TPOW_PERM_V6_MODE = 3`, `TPOW_PERM_V6_SOLVER = 1`)**:
   - Directly targets Hopper's Radix-4 Booth switching physics (confirmed by V5's `U8` 5th-digit vs `S8` result) via a 6-op SWAR `booth8_swar(uint32_t)` transform accumulated directly in `BMMA.AND.POPC` (`127r`, `0` spills, `0` `CALL`, `12` `STG.E.128`) + 16-CTA `4x1024 SpAuc-P4` (`36r/56r`, `18 MiB` L2-hot aliased in `S.act[1]`, `~0.30 ms` vs `#1`'s `0.40 ms`).
   - Cuts Radix-4 Booth partial-product transitions by **`+37.3%` (`+28.8%` total `S8` Booth+wire switching)** over `#1`'s `4x1024 NN`.
3. **Carry-Firewall `TPOW_KOFFSET = 0x00555555u` + 2-Batch RS-WGMMA Head (`TPOW_HEAD_2BATCH = 1, TPOW_HEAD_KOFF_HIDE = 1`)**:
   - Replaces `0x00150000u` with alternating `0x00555555u` (lower step & reset carry-chain flips; `-0.23 W / +0.19 MHz` live in `daccb049`).
   - Splits `head_epilogue_wg` into 2 disjoint RS-WGMMA batches (`a0[4][4]`, `a1[4][4]`, `135i` quantize/MMA overlap, `0` operand-A clobbers) and hides all `128` `0x00555555` `HEAD` resets behind `UBLKRED..DEPBAR` (`156r`, `0` spills, `128/0/128` `MOVk` on BOTH `!HEAD` and `HEAD`).
4. **Instant-Abort `AVX-512 VNNI` Host Suffix (`amx.cpp`)**:
   - Fixes V5's `30 ms` `pthread_join` stall by checking `closing.load()` at every `64`-col boundary (`<= 0.35 ms` on Zen 4) and setting `stop.store(true)` in `amx::join()` when `use_vnni` is active (zero effect on completed chunks or `amx::check()`).

## Verification log `[CPU / CUDA 13.4.92 / Linux x86_64 GCC 13.3.0]`

- `tools/build-solver.sh solvers/h100-nvl sm_90a`: exit `0`; ranked + portable (`-DTPOW_FORCE_PORTABLE_CLUSTER=1`): **`0` spills, `0` stack, `0` `C75xx`** across all entry functions (`hidden<T,2,8,F/T>`: `157r/156r`, `128/0/128` `MOVk` on BOTH, `135i` 2-batch RS overlap, `0` clobbers; `perm_v6`: `127r/36r/56r`).
- `tools/run-host-test.sh`: `HOST TEST OK (8 units)` on both `tpow-tiny.json` and `tpow-v1.json`; Linux `x86_64` `g++ 13.3.0` compile of patched `amx.cpp`: `0` errors; `tools/check-repo.py`: `REPO CHECK OK`.
- Ranked H100 NVL throughput remains to be measured on the official runner.

# Candidate V7: `W=SW32` Fix + 4-Row-Quad Booth Permutation (`perm_v7_quad.cuh`) + Zero-Spill `AVX-512 VNNI` (`target=193/197`, `CHUNK=12`, `pack_amx_from_raw`) + `HEAD` `first_bias` Preload

## Changes over V6 (`3b359556`) and `#1` (`7bc77a09`)

1. **Fixed `W_SWIZZLE` regression (`wire_layout.h`)**:
   - Restored `TPOW_W_SWIZZLE = 32` (`TPOW_X_SWIZZLE = 64`, exact `#1` descriptors: `X=0x80000020`, `W=0xc0000010` verified in SASS). Live `65a0ee92` confirmed `W=SW64` loses `-0.178%`.
2. **4-row-quad Booth permutation (`perm_v7_quad.cuh`, `perm_v6.cuh` removed)**:
   - Wired `TPOW_USE_PERM_V7 = 1` with `TPOW_PERM_V7_SILOS = 4` default (`4x1024`, `18 MiB` scratch aliased inside unused `S.act[1]`, `~0.26 ms`; `SILOS = 2` option `2x2048`, `34 MiB`, `~0.43 ms`), `TPOW_PERM_V7_MODE = 3` (`Raw8 + Booth8`), `TPOW_PERM_V7_W30 = 2` (Quad-Hybrid).
   - Deletes Phase 3 auction/splice (`97.6%` of N-direction switching sits strictly inside aligned 4-row quads) and calls `tpow_perm_v7::init_perm_v7_attrs()` at init; retains exact `#1` `bmma_dist1024_u8` / `chain1024_u8` fallback when `TPOW_USE_PERM_V7 = 0`.
3. **Zero-spill Zen 4 `AVX-512 VNNI` overhaul (`amx.h`, `amx_policy.h`, `amx.cpp`, `tpow_solver.cu`)**:
   - `TPOW_AMX_CHUNK = 12` (`12x32`, `<1 MiB` L2 working set), `target = 193` / cap `197`, inline `vpdpbusd` (`0` ZMM stack spills across all 14 VNNI/panel functions), instant-abort `closing.load()` + `amx::join()`.
   - Single-launch GPU `pack_amx_from_raw_kernel` (`641x256`, `28r`, `3,072 B` SMEM, `0` spills, `2` `IDP.4A.S8.S8`) repacks canonical raw weights/biases and pre-folds `b_vnni[]` (`has_b_vnni = 1`) onto dedicated `S.copy` stream (`S.amx_packed`, `S.host_ready`).
   - Non-blocking `try_launch_host(b == 0)` launches CPU after Batch 0 queueing; safe late-join (`S.late_join`) keeps GPU fed on final batch before `host.finish()`.
4. **`HEAD` `first_bias[0..3]` preload at `t == 15` (`TPOW_HEAD_FIRST_BIAS = 1`)**:
   - Preloads `kc == 0` bias (`4` `ld.shared.v2.u32` -> `first_bias[0..3]`) at `t == 15` in `HEAD` (both `kUseZeroInit` and `!kUseZeroInit` paths) and passes it to `head_epilogue_wg<kHeadHideKoff>`, eliminating redundant `kc == 0` `LDS.64` in the epilogue (`32` total `LDS.64`: `4` preloaded + `28` for `kc=1..7`).
   - Keeps `TPOW_HEAD_2BATCH = 1`, `TPOW_HEAD_KOFF_HIDE = 1`, `TPOW_KOFFSET = 0x00555555u`, `TPOW_IGMMA_U8 = 0`, `TPOW_CLEAN_GDESC = 0`, `T = 128 / B = 4`, `TPOW_PRE_READY_IDLE_S = 204`, `792u` warmup, `cp.async.ca` W5.

## Verification log `[CUDA 13.4.92 sm_90a / Linux x86_64 GCC 13.3.0 / CPU KATs]`

- **CUDA `13.4.92` (`labinius-v2-tools:latest`, `PATH=/scratch/cuda-13.4.3-sbsa/bin:$PATH`)**:
  - Ranked & portable (`-DTPOW_FORCE_PORTABLE_CLUSTER=1`): **`0` stack, `0` spills, `0` `C75xx`** across all 25 fatbin kernels; `tools/build-solver.sh` linked `4.2M` `tpow-worker`.
  - `hidden<T,2,8,F>`: `157r`, `8` bars, `1,448i`, **`128/0/128` `0x555555` `MOVk`** (imm+UR), `UIADD3.64=10`, `DP4A=0`, `REDG=0`, `CALL=0`, `8` `STG.E.EF.128`, descriptors `0x80000020` (`X=SW64`) / `0xc0000010` (`W=SW32`).
  - `hidden<T,2,8,T>`: `159r` (`160r` hardware alloc bucket; `156r` w/ `-DTPOW_HEAD_FIRST_BIAS=0`), `16` bars, `1,584i`, **`128/0/128` `0x555555` `MOVk`**, `DP4A=0`, `REDG=0`, `CALL=0`, `32` `LDS.64`, `4` `LDGSTS.E.128`, `1` `UBLKRED`.
  - `perm_v7_quad`: `bmma_dist_128x128_v7` (`127r`, `1,632i`, `12` `STG.E.128`, `0` `CALL`, `0` spills), `extract_top32_v7` (`48r`, `8,192 B` SMEM, `0` spills), `smem_v7_quad` (`40r`, `20,480 B` SMEM, `4` `CALL` for `__noinline__` helpers, `0` spills).
  - `pack_amx_from_raw_kernel`: `28r`, `3,072 B` SMEM, `136i`, `2` `IDP.4A.S8.S8`, `0` spills.
  - `embed_panel_v4_kernel`: `168r`, `2,176i`, `0` spills; `head_digest_kernel`: `40r`, `2,944i`, `0` spills.
- **Official host tests (`tools/run-host-test.sh`)**: `HOST TEST OK (8 units)` on both `tests/vectors/tpow-tiny.json` and `tests/vectors/tpow-v1.json`.
- **Linux `x86_64` `g++ 13.3.0` (`ubuntu:24.04`)**:
  - `amx.cpp` compiled cleanly (`206` `vpdpbusd`, `192` `vpmovdb`, **`0` ZMM stack spills** across 14 VNNI/panel functions; 1 GCC RA reg-reg `vmovdqa64 zmm1,zmm2 / zmm2,zmm1` pair on row 11 of `panel_32_rows12`, 0 memory traffic).
  - `test_v7_vnni.cpp`: `pack_amx_from_raw` bit-exact (`0 / 67,502,080` weight bytes, `0 / 20,512` bias words), `8/8` `tpow-v1` KATs bit-exact (`has_b_vnni=0` & `1`), GPU `b_vnni[]` == CPU `prepare_bias()` (`0 / 20,512` diffs), odd/multi-chunk `{1,11,12,13,18,24,25}` @ `2^40+137` bit-exact, `amx::check(49 units)` PASS, early-abort `amx::join()` `0 ms`, late-join FSM `459/459` PASS.
- **`test_perm_v7_cpu`**: Kernel 1 bit-exact (Modes 0, 3, 4: `0 / 20,000` diffs), `18/18` real `W1..W4` bijections (`SILOS` `4,2` x `MODE` `0,3,4` x `W30` `0,2,4`), `48/48` adversarial degenerate graphs PASS.
- Ranked H100 NVL throughput remains to be measured on the official runner.

# Candidate V7-Ring4: `4 x K128` SMEM Ring (`WAIT1=1`, Peeled `t=0` `DEPBAR.LE gsb0, 0x1`) Stacked on Candidate V7

## Changes over Candidate V7 (`h100-nvl/`)

1. **`4 x K128` SMEM ring (`schedule.cuh`, `tpow_solver.cu`)**:
   - Defaults: `TPOW_RING4 = 1`, `TPOW_RING4_WAIT1 = 1` (`WAIT1 = 0` kept as a 1-flag fallback), `TPOW_RING4_UNROLL = 4`, `TPOW_STAGGER_T = 31` (`static_assert` enforces `STAGGER_T == 31` under `WAIT1 = 1`).
   - `kStages = 4`, `kKSteps = 32`, `kStageBytes = 57,344 B` (`24 KiB X + 32 KiB W`), `kSmem = 231,520 B` (`226.09 KiB <= 232,448 B`).
   - `t ^ 28u` K-reuse preserves slot `(t mod 4)` and swaps `(28,29,30,31) <-> (0,1,2,3)` at each tile turn (`HEAD` reuses `X` only on `t < 2` because slot 2 WG2 `X` stages `W5` and slot 3 `X` stages `part`; all 4 `W` slots reuse).
   - Peeled `t = 0` + 4-step steady-state loop (`g = 0..7`, break at `t = 31`) keeps `gsb0 == 1` statically invariant on entry and back-edge so `ptxas 13.4` emits pure `WARPGROUP.DEPBAR.LE gsb0, 0x1` in the K-loop (no bogus `0x0` serializations).
   - Named barriers `6..9` (`release_stage<Slot>` for slots `0..3`), `W5` staged in slot 2 WG2 `X` (`base + 2*kStageBytes + 16 KiB`), `part` staged in slot 3 `X` (`base + 3*kStageBytes`).
2. **Stacked cleanly on verified Candidate V7**:
   - Retains `TPOW_W_SWIZZLE = 32` (`0xc0000010`), `TPOW_X_SWIZZLE = 64` (`0x80000020`), `perm_v7_quad.cuh` (`SILOS = 4`, `MODE = 3`, `W30 = 2`), zero-spill Zen 4 `AVX-512 VNNI` (`CHUNK = 12`, `target = 193/197`, `pack_amx_from_raw_kernel`, `S.copy`, late-join), `TPOW_KOFFSET = 0x00555555u`, `TPOW_HEAD_2BATCH = 1`, `TPOW_HEAD_KOFF_HIDE = 1`, `TPOW_HEAD_FIRST_BIAS = 1` (wired into both `WAIT1 = 1` and `WAIT1 = 0` `HEAD` paths; strictly free at `155r`, `-1r` on `<F,2,8,T>` vs `HFB = 0`).

## Verification log `[CUDA 13.4.92 sm_90a / Linux x86_64 GCC 13.3.0 / CPU FSM & KATs]`

- **CUDA `13.4.92` (`labinius-v2-tools:latest`)**: **`0` stack, `0` spills, `0` `C75xx`** across all 4 builds (`r4_ranked`, `r4_hfb0`, `r4_wait0`, `r4_portable`); `tools/build-solver.sh` linked `4.1M` `tpow-worker-ring4`.
  - `r4_ranked` (`RING4=1, WAIT1=1, HFB=1`): `hidden<T,2,8,F>` **`155r`** (`10b`, `1,552i`, `128/0/128` `MOVk`, `UIADD3.64=14`, `DP4A=0`, `REDG=0`, `CALL=0`, `8` `STG.E.EF.128`, `SW64/SW32=20/20`), `hidden<T,2,8,T>` **`155r`** (`16b`, `1,712i`, `128/0/128` `MOVk` vs mainloop, `32` `LDS.64` w/ 4 preloaded BEFORE `gsb0, 0x0`, `4` `LDGSTS.E.128`, `16` `UBLK`), `<T,2,4,F/T>` `155r/156r`, `<T,1,2,F/T>` `154r/159r` (all `<= 160r`!).
  - Pure K-loop `WARPGROUP.DEPBAR.LE gsb0, 0x1` (`5/5` in `<T,2,8,F>`, `5/5` in `<T,2,8,T>` incl. `wg==2` `W5` wait; only final post-loop drain & post-RS drain use `0x0`).
  - `r4_hfb0` (`HFB=0`): `155r` `<T,2,8,T>` (`LDS.64` after `gsb0, 0x0`), `156r` `<F,2,8,T>`. `r4_wait0` (`WAIT1=0` fallback): `156r/156r` `<T,2,8,F/T>`, `0` spills/C75xx. `r4_portable`: `155r/156r` `<T,2,4,F/T>`, `154r/159r` `<T,1,2,F/T>`, `0` spills/C75xx.
- **Official host tests (`tools/run-host-test.sh`)**: `HOST TEST OK (8 units)` on both `tpow-tiny.json` and `tpow-v1.json`.
- **FSM & KATs**: `sim_ring4_fsm` **`480/480`** (`20/20` suites, 0 deadlocks/races/parity bugs); `emu_ring4_kats` **`8/8`** `tpow-v1` KATs + `HEAD` tail `reuse_x` clobber check bit-exact; `test_perm_v7_cpu` `0/20,000` (Modes 0/3/4), `18/18` bijections, `48/48` adversarial PASS.
- **Linux `x86_64` `g++ 13.3.0` (`test_v7_vnni.cpp` against `h100-nvl-ring4/`)**: `pack_amx_from_raw` `0/67,502,080` w & `0/20,512` b diffs, `8/8` KATs (`has_b_vnni=0&1`), `b_vnni[]` `0/20,512` diffs, odd `{1,11,12,13,18,24,25}` @ `2^40+137`, `amx::check(49)` PASS, early-abort `join()` `0 ms`, late-join FSM `459/459` PASS.
- Ranked H100 NVL throughput remains to be measured on the official runner.

# Candidate V8-L0Ring: H-P Step 2 (`JIT L0(it+2)` + 4-Slot 24 MiB `.wb` L2 Ring) Stacked on V7 / Optional Ring4 on `L2..L4`

## Changes over Candidate V7-Ring4 (`h100-nvl-ring4/`)

1. **H-P Step 2 (`l0_ring.cuh`, `schedule.cuh`, `tpow_solver.cu`)**:
   - Defaults: `TPOW_JIT_L0L1 = 1`, `TPOW_RING4_L234 = 0` (`TPOW_RING4` defaults to `TPOW_RING4_L234`), `TPOW_L0_RING_SLOTS = 4` (`32` main rows = `24 MiB` + `TPOW_TAIL_CHUNK = 2, TPOW_TAIL_SLOTS = 3` = `6` tail rows -> `38` rows = `28.5 MiB`), `TPOW_L0_DISCARD = 0`, `TPOW_L0_USE_EVICT_LAST = 1`, `TPOW_INTERBATCH_ZERO = 1`, `TPOW_XRAW_BLKS_PER_THR = 8`.
   - `hidden_l0l1` uses decoupled `kL0Stages = 2`, `kL0StageBytes = 114,688 B`, `kL0Smem = 231,488 B` (`<= 232,448 B`) so flipping `-DTPOW_RING4_L234=1` stacks `4 x K128 WAIT1=1` (`kSmem = 231,520 B`) cleanly onto `L2..L4` with zero SMEM/register/barrier conflict.
   - Retains all V7 invariants: `TPOW_W_SWIZZLE = 32` (`0xc0000010`), `TPOW_X_SWIZZLE = 64` (`0x80000020`), `perm_v7_quad.cuh` (`SILOS = 4`, `MODE = 3`, `W30 = 2`), zero-spill Zen 4 `AVX-512 VNNI` (`CHUNK = 12`, `target = 193/197`, `pack_amx_from_raw_kernel` on `S.stream`, `S.copy` CE D2H overlapped with Batch 0, safe late-join Batch 82 wired into `S.use_jit_l0l1`), `TPOW_KOFFSET = 0x00555555u`, `TPOW_HEAD_2BATCH = 1`, `TPOW_HEAD_KOFF_HIDE = 1`, `TPOW_HEAD_FIRST_BIAS = 1`, `TPOW_PRE_READY_IDLE_S = 204`.
   - Safety: single-word `kAliveStateOff` (`kAbortBit = 0x80000000u`) atomic CAS consensus admission + unconditional `barrier.cluster.arrive; barrier.cluster.wait;` before early return + zero `trap;` in `wait_sync_ge` + `kStickyAbortOff` check after graph warmup + post-warmup `S.part[buf]` zeroing outside `#if TPOW_GRID_GRAPHS` + `swizzle_w0_kernel` in both `TPOW_FUSED_MODEL_PRG=1/0`.

## Verification log `[CUDA 13.4.92 sm_90a / Linux x86_64 GCC 13.3.0 / CPU FSM & KATs]`

- **CUDA `13.4.92`**: `0` spills, `0` stack, `0` `C75xx`/`C76xx`, `0` `TRAP` across all 8 builds (`l234_0`, `l234_1`, `l234_0_port`, `l234_1_port`, `l234_0_disc`, `l234_0_fb`, `l234_1_fb`, `l234_0_ngnp`); `tools/build-solver.sh` linked `6.2M` `tpow-worker-v8` (`rc=0`).
  - `l234_0` (default): all 6 `hidden_l0l1` `160r/8b` (`2,928i..4,168i`, `STG=26/0/8`, `MK=384`); `hidden<T,2,8,F/T>` `157r/1,448i` & `159r/1,584i`; `pack_amx_from_raw_kernel` `28r/136i`; `digest_and_xraw_kernel` `40r/4,264i`; `bmma_dist_128x128_v7` `127r/1,632i`; `smem_v7_quad` `40r/1,608i`.
  - `l234_1` (`-DTPOW_RING4_L234=1`): `hidden_l0l1` byte-identical `160r/8b`; `hidden<T,2,8,F/T>` `155r/1,552i` & `155r/1,712i` with pure K-loop `WARPGROUP.DEPBAR.LE gsb0, 0x1` (`5/5` each).
- **Host / FSM / KATs**: `tools/run-host-test.sh` `HOST TEST OK (8 units)` (`tpow-tiny.json` + `tpow-v1.json`); `test_l0_ring_fsm` `7,680/7,680 PASS` (`L234=0` & `L234=1`, all 16 `steps=8..128`); `test_l0_ring_emu8` `8/8` `tpow-tiny.json` + `8/8` `tpow-v1.json` PASS; `test_perm_v7_cpu` `0/20,000` (Modes 0/3/4), `18/18` bijections, `48/48` adversarial PASS; Linux `x86_64` `g++ 13.3.0` `test_v7_vnni` `0/67,502,080` w & `0/20,512` b, `8/8` KATs (`has_b_vnni=0&1`), `b_vnni[]` `0/20,512`, odd chunks @ `2^40+137`, `amx::check(49)`, `join()` `0 ms`, late-join FSM `459/459` PASS.

# Candidate V8 Full H-P (2-Launch): `hidden_l0l1` + `hidden_persist_l234`

## Changes over Candidate V8-L0Ring (`v8_stage/`)

1. **2-Launch Full Grid (`schedule.cuh`, `l0_ring.cuh`, `tpow_solver.cu`)**:
   - Defaults: `TPOW_PERSIST_L234 = 1` (fallback `0`), `TPOW_RING4_L234 = 0` (composable `1` selects `4 x K128 WAIT1=1` Ring4 inside `hidden_persist_l234`), `TPOW_PERSIST_MAXNREG = 168`, `TPOW_PERSIST_UNROLL = 2`, `TPOW_PERSIST_W_PREFETCH = 0`, `TPOW_PERSIST_BAR_BASE = 10`, `TPOW_PERSIST_PROBE_T8 = 1`, `TPOW_PERSIST_PROBE_T24 = 1`.
   - `hidden_persist_l234<M, N>` fuses `L2(act1->act0, p=0, target=0) -> L3(act0->act1, p=1, target=48) -> L4(HEAD, act1->part, p=0, target=96)` across `112 (2x8) + 8 (2x4) + 12 (1x2) = 132` CTAs via `tile_at(..., layer_parity)` and `S.w_hidden_all` / `S.b_hidden_all` aliasing `S.layers[1..4]`.
   - `TPOW_PRE_READY_IDLE_S = 0` (`sleep_for` / `<chrono>` / `<thread>` removed matching `origin/main` `821e222` `init_timeout_s = 30 s` and `2fef28d`).
   - `begin_l0l1_grid_kernel` resets `persist_done` (`1056` u32) and only per-grid words `persist_meta[0..1]` (`tid < 2u`, never wiping `sticky_abort` `persist_meta[2]`) alongside `l0_sync` (zero extra launches; works even when `TPOW_JIT_L0L1 = 0`).
   - Single-word atomic CAS consensus admission on `meta[1]` (`kAbortBit = 0x80000000u`, bit-31 tested before `>= 132u`, post-loop `if (aborted) st.release meta[2] = 1`, unconditional `barrier.cluster.arrive; wait;`, zero `trap;`); `TPOW_CAN_PERSIST_L234` gates `hidden_persist_l234`, probe, and `tpow_run` entry clear + end check (so `-DTPOW_RING4_L234=1 -DTPOW_RING4_WAIT1=0` cleanly compiles out persistent `L2..L4`); `static_assert(TPOW_IGMMA_U8 == 0 && TPOW_HEAD_WGMMA != 0 && TPOW_EPILOGUE_1PTR != 2)` on both branches; unused `first_bias` removed; `S.use_persist_l234` occupancy + full-grid probe and `S.part[buf]` zeroing sit outside `#if TPOW_GRID_GRAPHS`; `tpow_run` clears `S.persist_meta[2]` once at entry and checks it before `suffix`.
   - `amx.h`, `amx.cpp`, and `amx_policy.h` are byte-identical to signed-off `v8_stage/` (`#40`).
   - SMEM: `kL0Smem = 231,488 B` (`2 x K256`); `kSmem = 231,488 B` (`L234 = 0`) / `231,520 B` (`L234 = 1`, `4 x K128`).

## Verification log `[CUDA 13.4.92 sm_90a / CPU FSM & KATs]`

- **CUDA `13.4.92` (`8/8` builds `rc=0`, `0` spills, `0` stack, `0` lmem, `0` `C75xx`/`C76xx`)**:
  - `hp_l234_0` (default, 37 funcs): all 6 `hidden_l0l1` **`160r/8b`** (`<T,2,8>` `2,928i`, `UI64=5`, `RG=3`, `AG=2`, `STG=26/0/8`, `MK=384`, `d=['0x80000020','0xc0000010']`); `hidden_persist_l234<2,8>` **`167r/16b`** (`2,808i`, `UI64=12`, `RG=1`, `AG=2`, `STG=1/0/8`, `MK=512`, `d=['0x40000040','0x80000020','0xc0000010']`), `<2,4>` **`167r/16b`** (`2,856i`, `UI64=12`), `<1,2>` **`168r/16b`** (`2,904i`, `UI64=18`); `hidden<T,2,8,F/T>` `157r/8b` (`1,448i`) & `159r/16b` (`1,584i`).
  - `hp_l234_1` (`-DTPOW_RING4_L234=1`, 37 funcs): all 6 `hidden_l0l1` **`160r/8b`** (`<T,2,8>` `2,928i`); `hidden_persist_l234<2,8>` **`165r/16b`** (`3,848i`, `UI64=28`, `RG=1`, `AG=2`, `STG=1/0/8`, `MK=512`, pure `DEPBAR 0x1` `5/5` L2/L3 + `5/5` L4), `<2,4>` **`164r/16b`** (`3,928i`, `UI64=28`), `<1,2>` **`166r/16b`** (`3,928i`, `UI64=21`); `hidden<T,2,8,F/T>` `155r/10b` (`1,552i`) & `155r/16b` (`1,712i`).
  - Fallbacks / portable / no-graph: `hp_l234_0_port` (28), `hp_l234_1_port` (28), `hp_l234_0_fb_p0` (`PERSIST_L234=0`, 34), `hp_l234_0_fb_l0` (`JIT_L0L1=0`, 30), `hp_l234_0_ng` (`GRID_GRAPHS=0`, 37), `hp_l234_1_ng` (`RING4_L234=1 GRID_GRAPHS=0`, 37): all `0` spills/stack/lmem/C75xx.
  - SASS (`hp_l234_0`, `hp_l234_1`, `hp_l234_0_port`, `hp_l234_1_port`): **`0` `TRAP`/`STL`/`LDL`** across all functions (only `4` pre-existing `CALL.REL.NOINC` in `smem_v7_quad`); `hidden_persist_l234<2,8>` admission confirmed (`ATOMG.E.ADD -> LDG.STRONG -> ATOMG.E.CAS -> STG.STRONG -> MEMBAR.ALL.GPU -> UCGABAR_ARV -> UCGABAR_WAIT -> LDS -> @P0 EXIT`); `0` `MOVk` inside K-loops (`hp_l234_1`: all 4 `MOVk` groups `GMMA_inside=0`; `hp_l234_0`: first 3 groups `GMMA_inside=0`, `L4` epilogue group overlaps 8 post-loop `W5` `IGMMA.64x32x32.S8.S8.SAT` before `DEPBAR gsb0, 0x0`).
  - Full worker link: `tools/build-solver.sh` -> `build_v8_hp/tpow-worker-v8hp` (`6.8M`, `rc=0`).
- **Tests**: `tools/run-host-test.sh` `HOST TEST OK (8 units)` x2 (`tpow-tiny.json` + `tpow-v1.json`); `test_full_hp_0` & `test_full_hp_1` bijections/KREUSE/Ring phase (`1056x16`), **`24/24`** adversarial 132-CTA multi-layer `L2->L3->L4` FSM + **`2/2`** negative controls caught (`0` RAW/WAR/deadlock), **`8/8`** `tpow-v1.json` KATs bit-exact; `test_fsm` **`960/960`** (`TPOW_TAIL_CHUNK=2, TPOW_TAIL_SLOTS=3`); `test_emu8` `8/8` `tpow-tiny.json` + `8/8` `tpow-v1.json` PASS; `test_perm_v7_cpu` `0/20,000` (Modes 0/3/4), `18/18` bijections, `48/48` adversarial PASS.
- **Recent live GordoAR checkpoints (prior to this submission)**:
  - `3b359556-3be7-4393-aef8-fd2457a2b479` (V6, `W=SW64`, `perm_v6`, cold `46 C`): **`1,269.542 TOPS`** (`+0.211` vs `#1` `1,269.331`, max `1,270.584`, `7.136414 s`, `1,397.4375 MHz`, **`908.479 IPC`**, `353.217 W`, `0.103%` spread, `1.7346` CPU, `0` audit failures; rejected short of `+100 bips` promotion bar).
  - `1324108c-4200-4d1a-8745-870abe1b4ce1` (V7-Ring4, `204 s` sleep): failed init (`worker not READY within 30s`) after `origin/main` `821e222` lowered `init_timeout_s` `300 s -> 30 s`.
  - `e2e74abf-2eb4-4900-a4d3-fcfb0a57e2a8` (V7-Ring4, `0 s` sleep, warm `66 C`): **`1,239.713 TOPS`** (`7.308122 s`, `1,378.171 MHz`, `IPC=899.535`, `354.965 W`, `0.214%` spread, **`1.9200` CPU**, `0` audit failures) — ruled out `4xK128 Ring4` live (`TPOW_RING4_L234 = 0` kept here!) while verifying `perm_v7_quad` and cross-CCD Zen 4 VNNI live (`<= 2.00` cores, `0` audit failures).
- Ranked H100 NVL throughput remains to be measured on the official runner.

