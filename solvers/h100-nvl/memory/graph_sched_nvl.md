# H100 NVL Macro-Topology, Graph & `S.aux` Scheduling Campaign (`ff-graph-sched`)

Measured directly on real `400 W` `NVIDIA H100 NVL 94GB` (`h100-nvl-vm-1`, CUDA `13.4.92`, `sm_90a`) atop `e6d290b` / `dc631c5`.

## Hardware Topology Findings (`probe_topo.cu` + `w1_prof`)

* **Measured GPC / SM layout of `h100-nvl` (`132` SMs, `60.00 MiB` L2, `232,448 B` max opt-in SMEM)**:
  * `6 × 18 SMs + 1 × 16 SMs + 1 × 8 SMs = 132 SMs` across 8 GPCs.
  * `cudaOccupancyMaxActiveClusters` at `384` threads, `231,456 B` SMEM (`NonPortableClusterSizeAllowed=1`):
    * `C=1: 132`, `C=2: 66 (132 SMs)`, `C=4: 30 (120 SMs)`, `C=6: 17 (102 SMs)`, `C=8: 15 (120 SMs)`, `C=10..14: 7`, **`C=16: 7 (112 SMs)`**.
  * `8 × C16` (`128` SMs) runs in **2 waves** (`2.242 ms` vs `1.125 ms`), and `16 × C8` (`128` SMs) runs in **2 waves** (`2.242 ms`).
  * `7×(2×8) + 1×(2×4) + 6×(1×2) = 132 SMs` (`TPOW_SIDE_TOPO=2`) is the unique max-cluster-size 1-wave partition (`M16_0..6` in GPCs 1..7, `M8_0` in 8-SM GPC 0, `S2_0..5` in the 6 spare 2-SM TPCs `smids 120..131`).
* **Per-stream `%globaltimer` profile (`w1_prof`, `N=2^22`, `dc631c5` / `e6d290b`)**:
  * `L1..L3`: `main = 5.292–5.364 ms`, `mid = 5.289–5.358 ms` (`+0.000 ms` overhang), `side8 = 5.299–5.366 ms` (`+0.008..+0.014 ms` overhang), `tail4 = 5.293–5.364 ms` (`+0.006..+0.008 ms`).
  * `L4+head`: `main = 5.399–5.467 ms`, `mid = 5.398–5.465 ms`, `side8 = 5.400–5.469 ms` (`+0.005..+0.006 ms` overhang).
  * `make_model = 2.153 ms` total (`0.03%` of `7.25 s`).

## Kept Improvement: `TPOW_DIG_IN_GRAPH=1` (`head_digest_graph_kernel` Inside `bundle_graph` + Idle-Warp `.cs` Zeroing)

* **Mechanism**:
  * Captures `head_digest_graph_kernel` (`512` threads / `128` units / `67.6 KiB` SMEM, `792` blocks = `6 × 132` exact waves, `REG:47 STACK:0`) directly inside `bundle_graph[buf]` on `S.stream`, reading `{DigestMidstate, first, valid_b, padded_b}` from a H2D-staged `DigestInput` (piggybacked on `S.h2d` with `EmbedInput` — zero extra events or SM launches).
  * Phase 1 (`512` threads) reads `S.part[0]` with `ld.global.cs.v4.u32` and quantizes into SMEM. After `__syncthreads()`, Phase 2 overlaps SHA-256 (`tid < cnt`, `128` threads) with **idle-warp zeroing** (`tid >= cnt`, `384` threads) via `st.global.cs.v4.u32` — eliminating `S.aux` GPC fragmentation/contention, all `cudaMemsetAsync(S.part)` calls in `tpow_run`, `S.part[1]` (`207 MB` VRAM), and `5` stream/event ops per bundle.
  * Standalone `207.6 MB` microbench (`probe_dig_embed`): `0.1981 ms` (`512T/128U + cudaMemset`) -> **`0.1595 ms/bundle`** (`-20%`, `6.60 ms` across `41.4` bundles).
* **Verification & Measurements (`h100-nvl-vm-1`, `400 W`, `N=2^22`, vs `dc631c5`)**:
  * **Gates**: `HOST TEST OK` (`tpow-v1` + `tpow-tiny`), `TPOW_BUILD_SANDBOX=required sm_90a` PASS (`all 12 hidden STACK:0 REG:158/160`, `head_digest_graph_kernel REG:47 STACK:0`), `12/12 verify_exact_ext.py` PASS, `5/5` multi-call `kBatchUnits=101,376` boundary exactness (`101375/101376/101377/203000/3`) PASS.
  * **GPU-pure `2^22` ABBA (3 independent suites)**:
    * Wave 4 `w3_dig512_graph` (`L1noEF`): **`3/3` wins** (`+0.031, +1.723, +0.079`, mean `+0.611 TOPS`).
    * Wave 4 `w3_dig512_cs_graph` (`.cs`): **`2/2` wins** (`+0.677, +0.690`, med/mean **`+0.683 TOPS`**).
    * Final committed `cand_gpu` vs `ctrl_gpu`: **`2/2` wins** (`+0.029, +2.494`, med/mean **`+1.261 TOPS`**, `dEff=+0.00090`, `dW=-0.03 W`).
    * Combined GPU-pure ABBA: **`7/7` pairs won** (plus `6/6` positive Stage-1 runs).
  * **Full-VNNI `2^22` ABBA (`cand_vnni` vs `ctrl_vnni`, 3 pairs)**:
    * `P0`: `-3.081` (`-7.5 MHz` bin step, **`dEff=+0.00308`**, **`dW=-0.25 W`**, `CPU=1.9435` vs `1.9455`).
    * `P1`: **`+3.005 TOPS`** (`1,259.125` vs `1,256.120` at iso-`1290 MHz`, **`dEff=+0.00215`**, **`dW=-0.05 W`**, `CPU=1.9429` vs `1.9452`).
    * `P2`: `-0.087` (iso-`1290 MHz`, **`dW=-0.48 W`**, `CPU=1.9431` vs `1.9447`).
    * **`3/3` cooler (`med_dW=-0.25 W`), `3/3` lower CPU (`1.9435` vs `1.9455`), `med_dEff=+0.00215`**.

## Documented Dead Ends (Real `400 W` H100 NVL)

| Variant | Stage-1 Δ vs Anchor (`N=2^21` / `2^22`) | Verdict & Root Cause |
|---|---:|---|
| `w1_topo_128_pure8` (`8×(2×8)`) | `-478.15 TOPS (-38.0%)` | Dead end: `max_active_clusters(16)=7` on `6×18+1×16+1×8` GPCs -> forces 2-wave launch (`2.24 ms` vs `1.12 ms`). |
| `w1_topo_128_notail` (`128` SMs, 4 idle) | `-14.43 TOPS (-1.15%)` | Dead end: turning off 4 SMs (`-3.0%`) only raises SM clock `+1.7%` (`1305 -> 1327.5 MHz`) on Hopper's 400 W V-F curve. |
| `w1_topo_112_pure7` (`112` SMs, 20 idle) | `-105.45 TOPS (-8.39%)` | Dead end: `-15.2%` SMs only raises clock `+9.2%` (`1305 -> 1425 MHz`). |
| `w1_nobar` (per-layer stream barrier only) | `-129.90 TOPS (-10.33%)` | Dead end: `mid`/`side` slipping ahead of `main` between sub-grids fragments GPCs and triggers 2-wave launches (`eff 0.89 -> 0.755`). |
| `w3_side_topo1` (`7×(2×8)+10×(1×2)`) | `-3.35 TOPS (-0.27%)` | Dead end: dropping `2×4` `mid` cluster increases `X`/`W` traffic on 8 SMs (`SM 1290 -> 1275 MHz`). |
| `w1_part_l2` / `w1_part_l2_t64` (`24.8/12.4 MiB` L2 `S.part`) | `-7.45 / -6.75 TOPS` | Dead end: `TPOW_PART_EVICT_FIRST=0` evicts `W_4` from `30 MiB`/uGPU L2 slices + adds `8×` `L4+head` drain barriers (`umem` stayed `11%`). |
| `w1_dig_z` (inline `ld.cs` + `st.cs` same addr) | `-3.46` (`aux`) / `-1.13` (`stream`) | Dead end: same-address `ld.cs -> st.cs` serializes at `0.26 TB/s` (`1.586 ms` vs `0.160 ms` post-`__syncthreads()` idle-warp zeroing). |
| `w2_dig_*_aux` (`S.aux` digest variants) | `-0.24` to `-3.59 TOPS` | Dead end: running `head_digest` on `S.aux` contends with `embed` / fragments `L1` GPCs; moving onto `S.stream` inside `bundle_graph` wins cleanly. |
| `K`-sweep (`K=4, 6, 10, 11, 15, 22, 30`) | `-1.86` to `-3.47` (`K=6` flat) | Dead end: `K=8` is optimal on `2^22`; larger `K` grows `act`/`S.part` DRAM/TLB footprint with negligible further `W` reload savings. |
| `T=256 K=5` / `T=512 K=2` | `-3.36 / -3.37 TOPS` | Dead end: `tail4`'s `steps/4` row buffer (`48/96 MiB`) overflows `60 MiB` L2 (`umem` rose `11% -> 12%`). |
| `embed` `pairs=33..55` / `Pipe128` (`probe_embed_fast`) | `2.48–3.46 ms` vs `2.42 ms` | Dead end: fewer pairs throttle throughput (`N_SM*f` constant), `Pipe128` adds 2× WGMMA issue overhead (`03_mbar_rotP` reached `2.389 ms` `DIFFS=0`, superseded by `@neon-nvl-deep`'s `STAS.128` `2.351 ms`). |
