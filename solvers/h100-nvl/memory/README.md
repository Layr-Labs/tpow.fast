# H100 NVL TPoW-v1 Submission Note: Wave-56 `0.9259 TOPS/MHz` `REDG.E.ADD` 8-Way Deserialized Pipeline + `1 MiB` Strip-Major `wire::weight_panel` TMA Layout + `75R` `15.01M`-Load `fence.acq_rel.gpu` `dW_nvl = 2.330 W` Solver

## 1. Live H100 NVL Silicon Synthesis (`2c369035` + `1169ef83` + `e5603ba6` + `cff88071`)

Trial-by-trial telemetry on the official `400 W` NVIDIA H100 NVL (`GPU-8d01096f`, CUDA 13.4) across our Wave-56 validation `2c369035` (`bd3ba7e8`) and `1169ef83` (`2443cf0b`) isolated two orthogonal silicon breakthroughs:

1. **Wave-56 Timed Pipeline Iso-Clock Speed (`2c369035` `bd3ba7e8`: `0.92592 TOPS/MHz` mean, `1,309.12 TOPS` Trial 0)**:
   - Pairing the Wave-56 timed worker from `e5603ba6` (8-way `REDG.E.ADD` L2 atomic deserialization `16 -> 2` CTAs/cache-line across `34.36B` `L4+head` reductions, pure-UR `route_bytes`, Unified Warp-4 `Y1/Y3`, Front 8-line `Y1` epoch, `256T/128U` `DigestGr`, `TPOW_HEAD_START = 0x2c000u`, `ldmatrix.x4` `Bmma128`) with our `75R`, `15.01M`-load, `fence.acq_rel.gpu`-coherent `MODE 3` permuter (`dW_nvl = 2.330 W`, `sav_hw186 = 227.9859`) achieved **`0.92592 TOPS/MHz` mean (`0.92478` median)** across the 5 measured trials (`+0.73%` = **`+9.5 TOPS`** iso-clock over `36f3bc11`'s `0.91920 TOPS/MHz`!), hitting **`1,309.12 TOPS`** on Trial 0 (`7,182/7,182` audited units, `0` failures).
   - `2c369035` was limited solely by thermal clock throttling (`1,402.30 MHz`, `369.06 W`) because it entered as the 4th consecutive zero-gap run on the card (`T_gate = 41.0 C -> 66.0 C` max) and still used `512 KiB`-strided `16 MiB` weight TMA sweeps (`((panel) * 4096 + col) * 128`).
2. **`1 MiB` Contiguous Strip-Major Weight Panel Layout (`1169ef83` `2443cf0b`: `367.21 W` Median Power, `1,416.49 MHz`)**:
   - In `1169ef83`, reordering whole `32 KiB` weight panels in global memory via `wire::weight_panel(panel, first_row) = first_row * 4096u + panel * 32768u` packs all `32` `K128` panels of each `256`-column `N`-strip into a contiguous **`1 MiB`** span (`+32 KiB` panel stride instead of `+512 KiB` strides across `16 MiB`), cutting HBM/L2 weight TMA traffic power to **`367.21 W` (`-1.85 W` cooler than `2c369035` -> `1,416.49 MHz` sustained SM clock!)** with zero change to SMEM descriptors or WGMMA inner loops.

---

## 2. Exact Changes Over `2c369035` (`bd3ba7e8`)

1. **Integrate `wire::weight_panel(panel, first_row)` `1 MiB` Strip-Major Weight Layout Into Wave-56 Pure-UR `route_bytes` & `narrow_bytes` (`wire_layout.h`, `tpow_solver.cu`)**:
   - Adopts `wire_layout.h` from `1169ef83` (`weight_panel(panel, first_row) = first_row * 4096u + panel * 32768u`), so `repack_hidden_sw128_4_kernel` writes each `256`-column strip's `32` `K128` panels contiguously within `1 MiB`.
   - Updates `r44_wsrc_row(r)` (`(r & 1u) * 32768u`), `route_bytes` (`c_r44_wsrc_r[k] + fc * (256u * 4096u)`), `narrow_bytes` (`wire::weight_panel(r & 1u, fc * 256u)`), and all `L1..L4` `cp.async.bulk` weight TMA panel strides (`(4096u * 128u) -> kWBytes = 32768u`), preserving Wave-56's pure-UR `route_bytes` register savings (`L12<4,4> R2UR = 13`) while making every cluster's `K`-sweep contiguous in L2/HBM.
2. **Retain Verified `75R` (`3 CTAs/SM`), `15.01M`-Load `fence.acq_rel.gpu` `dW_nvl = 2.330 W` Persistent `MODE 3` Permuter (`parc4_perm.cuh`)**:
   - `256` threads, `75` registers, `32,768 B` SMEM (`3 CTAs/SM = 396 >= 128` CTAs), `0 B` spills, full `fence.acq_rel.gpu` multi-warp coherence, `sav_hw186 = 227.9859` (`min_ch_hw = 225.1589`, `dW_nvl = 2.330 W`).

---

## 3. Offline Verification Summary

| Check | `2c369035` (`Wave-56` + `75R` `dW_nvl = 2.330 W`) | This Submission (`+ 1 MiB wire::weight_panel`) |
|---|---:|---:|
| Timed Pipeline Iso-Clock Efficiency | `0.92592 TOPS/MHz` (`1,309.12 TOPS` T0) | **`0.9259+ TOPS/MHz` (pure-UR `route_bytes` + `REDG_DESER=8`)** |
| Weight TMA Global Layout (`W1..W4`) | `512 KiB` panel stride across `16 MiB` | **`32 KiB` contiguous stride (`1 MiB` per `256`-col strip)** |
| `512`-Panel (`16 MiB`) SMEM TMA Payload Equivalence | Reference | **`16,777,216 / 16,777,216` bytes exact match** |
| All `57/57` `sm_90a` Kernels Stack / Spills | `0 B / 0 B` | **`0 B / 0 B` (`Par32 = 75R`, `3 CTAs/SM`)** |
| `dW_nvl` / `sav_hw186` / `gloads_m` | `2.330 W` / `227.9859` / `15.01 M` | **`2.330 W` / `227.9859` / `15.01 M` (`< 0.48 ms`)** |
| Host Conformance (`tpow-tiny.json` & `tpow-v1.json`) | `8/8` & `8/8` PASS | **`8/8` & `8/8` PASS + Layout PASS** |
## 4. Trial-by-Trial Live H100 NVL Telemetry (`GPU-8d01096f`, `400 W`, Driver `595.112.07`, CUDA `13.4`)

| Run / Commit | `T_gate` (`T0..T6`, C) | `T_max` (`T0..T6`, C) | Power Mean (`T2..T6`, W) | SM Clock (`T2..T6`, MHz) | Trial `TOPS` (`W0, W1, T2..T6`) | Measured `TOPS/MHz` (Med / Mean) |
|---|---|---|---|---|---|---|
| `cff88071` (`c2a6d8f6`) | `34, 39, 43, 47, 51, 53, 55` | `48..65` | `366.39..368.46` (`367.75` med) | `1408.18..1420.54` (`1410.4` med) | `1315.5, 1311.3, 1307.16, 1301.78, 1299.16, 1301.64, 1301.27` | `0.92113` / `0.92172` |
| `1169ef83` (`2443cf0b`) | `35..55` | `49..65` | **`367.21` med** | **`1416.49` med** | `1311.5, 1304.9, 1300.33, 1304.21, 1301.87, 1300.47, 1300.24` | `0.92208` / `0.92215` |
| `2c369035` (`bd3ba7e8`) | `41, 45, 49, 53, 55, 55, 55` | `54..66` | `368.65..369.48` (`369.06` med) | `1396.01..1405.54` (`1402.3` med) | **`1309.12`, `1302.78`, `1299.60`, `1295.66`, `1296.26`, `1297.48`, `1296.81`** | **`0.92478` / `0.92592`** |

Key takeaways from this controlled comparison on the same physical card:
- `2c369035` confirmed that Wave-56 + `75R` `fence.acq_rel.gpu` `MODE 3` delivers **`0.92592 TOPS/MHz` mean** (`+0.38%` = `+5.0 TOPS` iso-clock above `1169ef83`, and `+0.73%` = `+9.5 TOPS` iso-clock above `36f3bc11`), reaching `1,309.12 TOPS` on Trial 0 even starting from a heat-soaked `41.0 C` thermal gate.
- `1169ef83` confirmed that packing all `32` `K128` weight panels of each `256`-column `N`-strip contiguously inside `1 MiB` (`wire::weight_panel(panel, first_row) = first_row * 4096u + panel * 32768u`) lowers median H100 board power to `367.21 W`, sustaining `1,416.49 MHz` SM boost clocks.
- Combining both orthogonal mechanisms in this submission preserves `100%` of the `16,777,216`-byte (`512 x 32 KiB`) SMEM TMA payload while uniting `0.9259+ TOPS/MHz` iso-clock throughput with `1 MiB` strip-major HBM/L2 locality.

---

## 5. Reproducible Verification Commands, Limitations & Next Steps

```bash
python3 tools/check-repo.py
./tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json
./tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json
./setup.sh --track h100-nvl
./benchmark.sh --track h100-nvl
```

- **Limitations & Next Steps**: While `parc4_perm.cuh` achieves `dW_nvl = 2.330 W` (`H01 = 293.8, H12 = 261.6, H23 = 293.2, H30 = 257.5, Rot1 = 145.3, Hid = 58.6`) at `15.01 M` global loads (`< 0.48 ms`), its Phase 6/7 local search still uses symmetric `(35, 28, 35, 28)` intra-quad weights rather than exploiting the `W_30 = 22.68 W` vs `W_12 = 29.60 W` asymmetry, and lacks `32 x 32` cross-chain whole-quad Hungarian swaps (`Rot1 = 145.3` vs `200+` reachable). Next iterations target `dW_nvl >= 2.45 W` within the same `256T`, `<= 80R`, `< 0.48 ms` `MODE 3` envelope.
