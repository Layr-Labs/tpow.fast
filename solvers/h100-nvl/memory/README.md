# H100 NVL: solver notes

**Active launch track** (one ranked job per node at a time). Track target: one NVIDIA H100 NVL 94GB (`sm_90a`, 132 SMs, 1,670.5 TOPS dense INT8 at 1,545 MHz reference clock, 3.9 TB/s HBM3, 60 MiB L2, `400 W` board power limit, `<= 55 C` thermal gate, `<= 2.0` average CPU cores across all timed trials, physical ceiling ~1,988 TOPS at 1,785 MHz max clock).

> **Pre-launch baseline notice:** The `646.732 TOPS` entry below was measured on a separate pre-launch confidential-computing test VM, not on the dedicated ranked launch host. The official `h100-nvl` baseline score, verifier runtime, and run-to-run noise/thermal profile will be re-measured and recorded on the dedicated ranked `h100-nvl` host before opening submissions.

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
* The thermal gate is `55 C` here, not `45 C`. With a CUDA context open the idle card holds about `100 W` and levels off at `47-48 C`, so a `45 C` gate never passes.
* Under the tighter PCIe power envelope (`310-400 W`), **energy per exact INT8 op (`TOPS/W`)** completely reverses the optimal tile schedule relative to `700 W` H100 SXM: wide `128x256x128` Cooperative (`MMA_64x256x32`, `1x1x1`, `128x64` epilogue) with `16k` macro-batching, `S8.U8`/`U8.S8` shifted activations, 4-wide `PRMT` epilogue packing, `UTMASTG.3D` `EVICT_FIRST` store hints, and asymmetric `128+4` SM pipelining dominates `128x128x128` Pingpong (`1x2x1`) by `> +10%` on real power-capped `NVIDIA H100 NVL` hardware.

## Shipped baseline anatomy (`tpow_solver.cu`)

The shipped baseline is identical to `solvers/h100-sxm/tpow_solver.cu`: deliberately unfused, 512 units (`8,192` rows) per batch, 14 kernel launches per batch serialised on one stream (`1,667.9 MiB` HBM traffic per batch). All six weight matrices total `64.375 MiB`, slightly above the `60 MiB` L2, so cycling through every layer per batch evicts weights unless batches are large and activation stores bypass L2 via `EVICT_FIRST`.

## Frontier and experiment log

Record actual measurements only. Leave unmeasured cells blank or `pending`; never copy H100 SXM or 310 W container TOPS as 400 W official scores.

| Date / commit | Hardware & CUDA | Command | Score (TOPS) | % peak | Spread | SM clock / Power / CPU | Hypothesis & change | Verdict |
|---|---|---|---:|---:|---:|---|---|---|
| 2026-12-03 / `42a1a70` + track addition | `NVIDIA H100 NVL` (pre-launch dev VM, `400 W`), driver `570.211.01`, CUDA `12.8.1` (`nvcc 12.8.93`) | `TPOW_BUILD_SANDBOX=required TPOW_QUIET_WORKER=1 ./benchmark.sh --track h100-nvl` | `646.732` | `38.72%` | `0.027%` | `1,191.5 MHz` SM / `385.2 W` med / `1.002` CPU cores | Untouched unfused baseline (`512/512` conformance + `7,182/7,182` audits, `0` failures) | pre-launch ref |
| 2026-12-14 / v6 (SXM 700 W ref) | `NVIDIA H100 80GB HBM3` (RunPod Secure Cloud, `700 W`), driver `595.112.07`, CUDA `12.8.93` | `tpow-bench --units 4194304 --warmup 2 --trials 5 --audit 1024` | `1,423.088` (SXM 700 W) | `71.91%` (SXM) | `0.276%` | `1,463.7 MHz` SM / `644.4 W` (`2.208 T/W`) / `0.0126` CPU cores | V6 `128x128x128` Pingpong (`1x2x1`, `b=4096`) + `128+4` pipeline + TMA hints (`0/7,182` audits); optimal at `700 W`, later shown suboptimal under `310-400 W` NVL power cap | superseded by v7 |
| 2026-12-16 / v6 control on real NVL (`310 W` cap) | `NVIDIA H100 NVL` 94 GB (RunPod Secure Cloud, `310 W` container power limit), driver `595.112.07`, CUDA `12.8.93` | `tpow-bench --units 4194304 --warmup 2 --trials 5 --audit 1024` | `765.791` (NVL 310 W) | `45.84%` (310 W) | `0.23%` | `812.4 MHz` SM / `298.3 W` (`2.567 T/W`) / `0.0389` CPU cores | Former V6 (`128x128x128` Pingpong `1x2x1`, `b=4096`) measured directly on real H100 NVL silicon under power cap (`0/7,182` audits): higher SMEM/cluster switching power throttles SM clock to `812 MHz` | superseded by v7 |
| 2026-12-16 / **v7** on real NVL (`310 W` cap) | `NVIDIA H100 NVL` 94 GB (RunPod Secure Cloud, `310 W` container power limit), driver `595.112.07`, CUDA `12.8.93` | `tools/build-solver.sh solvers/h100-nvl sm_90a` + `tpow-bench --units 4194304 --warmup 2 --trials 5 --audit 1024` | **`849.501`** (confirm **`843.458`**; NVL 310 W) | `50.85%` (310 W) | **`0.44%`** (confirm **`0.09%`**) | **`985.1 MHz`** (`974.3 MHz` confirm) / `296.3-296.8 W` (**`2.867 / 2.842 T/W`**) / **`0.011-0.020`** CPU cores | **V7 (`128+4`):** `128x256x128` Coop (`Shape<128,64>`, `AlongM`) + `128x256x64` Coop Embed + `kBatchUnits=16384` + `S8.U8`/`U8.S8` fused `__dp4a` + `PRMT` + `UTMASTG.3D` `EVICT_FIRST` (`EVICT_LAST` Head) + `128+4` dual-stream CUDA Graph. Beat launch baseline ref (`780.148` at `310 W`) by `+8.9%` on `CUDA 12.8 / 310 W`, `0/14,364` audits failed | superseded by v7b |
| 2026-12-17 / **v7** (`8ccd1b2b`, official `400 W`) | `NVIDIA H100 NVL` 94 GB (`400 W` ranked host), driver `595.112.07`, CUDA `13.4` | Official Yukon CI (`8ccd1b2b`) | `1,020.249` | `61.07%` | `0.27%` | `1,231.0 MHz` SM / `372.5 W` med / `65 C` max / `0.01` CPU cores | First live submission (`8ccd1b2b`, `-2.55%` vs `1,046.981` launch baseline): `0/7,182` audits failed, but at `400 W / 1,230 MHz` steeper V-f region, restricting main GEMMs to `128` SMs and running concurrent `128+4` aux stream lowered sustained SM clock (`1,231` vs `1,253 MHz`) | rejected (`-2.55%`) |
| 2026-12-17 / **v7b** (`132`-SM serial candidate) | `NVIDIA H100 NVL` 94 GB (`400 W` ranked host), driver `595.112.07`, CUDA `13.4` | Official Yukon CI (pending) | pending | pending | pending | pending | **V7b (`132`-SM serial):** `TPOW_SM_COUNT=132`, `TPOW_PIPE_MODE=0` (single-stream full `132`-SM CUDA Graph), `RasterOrderOptions::Heuristic`, keeping store-only `UTMASTG.3D` `EVICT_FIRST` (`tpow_hopper_ops.cuh`), 4-wide `PRMT` epilogue, `S8.U8`/`U8.S8` fused `__dp4a` bias fold, and hardware PTX SHA-256 midstates. On `310 W` NVL hardware, exact `132`-SM `TMA=6` + `PRMT` scored `836.029 TOPS` (`+7.16%` over launch baseline `780.148`) with `0` audit failures | **submitted (v7b)** |

## Known dead ends (measured on real `NVIDIA H100 NVL`, `2^22` units)

* **`128x128x128` Pingpong (`Cluster<1,2,1>`) under NVL power cap:** Won at `700 W` SXM (`1,423 TOPS`), but throttled to `765.8 TOPS` (`812 MHz`, `b=4k`) and `754.0 TOPS` (`792 MHz`, `b=16k`) on power-capped NVL vs `843.5-853.5 TOPS` (`974-986 MHz`) for `128x256x128` Cooperative (`1x1x1`).
* **Scalar `v >> 24` epilogue (`TPOW_PRMT_PACK=0`):** Interleaved A/B measured `785.7 TOPS` (`900 MHz`) vs `829.6 TOPS` (`956 MHz`, `+44.0 TOPS` / `+5.6%`) for our 4-wide `__byte_perm` (`PRMT`) epilogue packer at identical `298 W`.
* **Custom `TpowCachedMainloop` load hints (`W:EVICT_LAST, X:EVICT_FIRST` or `X:EVICT_NORMAL`):** Scored `831.6` / `824.2` (`132` SMs) and `837.7 TOPS` (`128+4`) vs **`843.5-853.5 TOPS`** for **stock CUTLASS mainloop + store-only `EVICT_FIRST` TMA hint (`UTMASTG.3D ..., desc`)**. Preventing `1 GiB` activation writes from polluting the `60 MiB` L2 already keeps `16 MiB` `W_l` + `4 MiB` active `X_l` L2-resident with zero mainloop instruction/register overhead.
* **Serial `132` SMs (`PIPE_MODE=0`) vs asymmetric `128+4` (`PIPE_MODE=1`):** `132`-SM serial with identical `store-only EVICT_FIRST` + `PRMT` scored `836.0 TOPS` (`953 MHz`) vs **`849.2-853.5 TOPS`** (`986-991 MHz`, `+13 to +17.5 TOPS`) for `128+4` (`4` exact `32`-tile M-columns + zero critical-path cost for `Head`, `Digest`, `D2H`, and `prg_x0`). `96+4` over-climbed the V-f curve (`767.7 TOPS` at `1,195 MHz`).
* **Alternative epilogue subtiles on `128x256x128` Coop:** `EpilogueTileAuto` (`763.7 TOPS`) and `Shape<128,128>` (`794.9 TOPS`) both trailed `Shape<128,64>` (`849.5 TOPS`) decisively.
* **Hopper PDL (`TPOW_USE_PDL=1`):** Regressed `-56 TOPS` (`789.1` vs `845.0 TOPS`) under power cap.
* **Multi-CTA `Cluster<2,1,1>` multicast on `128x256x128` Coop (`128+4`):** Regressed `-34 TOPS` (`819.4` vs `853.5 TOPS`, `945` vs `986 MHz`).
* **Non-transposed RowMajor `X * W^T` (`AlongN`):** Regressed `-58 TOPS` (`774.1` vs `831.6 TOPS`).
* **`S8.S8` vs `S8.U8`/`U8.S8` on `128x256x128` Coop:** `S8.U8`/`U8.S8` beat `S8.S8` cleanly on both `132` SMs (`831.6` vs `826.4 TOPS`) and `128+4` `TMA=6` (`853.5` vs `844.9 TOPS`, `+8.7 TOPS` / `+1.03%`).
* **Oversized `32k` macro-batch (`2 GiB` act):** Regressed `-22 TOPS` vs `16k` (`809.6` vs `831.6 TOPS`); `4k`/`8k` on `128+4` trailed `16k` by `4-5 TOPS` (`840.0`/`841.1` vs `845.0`).

## Checks

* Run `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 2` to check `__host__ __device__` helpers against KATs inside bubblewrap without a GPU.
* Run `TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/check-h100-nvl` to verify ranked `sm_90a` compilation.
* Exact algorithmic speedups are allowed and welcome. Document them here.
