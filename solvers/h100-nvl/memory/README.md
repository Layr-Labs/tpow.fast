# H100 NVL: Hybrid Hopper Solver Notes (`tpow-gpu-pow`)

## Architecture (`solvers/h100-nvl/`)
Combines the highest-efficiency `UTMASTG` CUTLASS 3.9.2 Cooperative kernels on `L0..L3` with our **pure custom PTX Hopper (`sm_90a`) in-register Fused `L4->L5` Head kernel** (`zero -lcuda` via `cudaGetDriverEntryPoint`, `0` register spills, `LDL=0, STL=0`):

1. **L0..L3 (`tpow_cutlass_gemm.cuh`):** CUTLASS 3.9.2 Cooperative `128x256x64` (`128x128` `UTMASTG` epilogue) on L0 and `128x256x128` (`128x64` `UTMASTG` epilogue, `S8.U8`, `2.155 TOPS/W`) on L1–L3. L3 emits standard signed `int8` directly (`xor_out_mask=0u`) so L4 needs zero bias folding.
2. **Fused L4 + L5 Head (`hidden_3wg_192x256_mcast_kernel<2,1,0,true>`, `tpow_hopper_kernels.cuh`):** Pure PTX `3-WG SwapAB 192x256x128` + `Cluster<2,1,1>` `2x` TMA multicast on `X` (`66` clusters = `132` SMs) + in-register `32x mma.m16n8k32` Head against pre-permuted `128 KiB` `W5_packed` (reusing dead `acc[0..15]` in-place -> `168` regs, `0` spills) + zero-atomic coalesced `P5[16, M, 32]` partials (`93.72%` TC active). Eliminates `2.08 GB/batch` (`550 GB/trial`) of `act[4]` HBM3 write+read traffic and the entire `HeadGemm` launch (`+10.17%` TOPS / `+9.61%` TOPS/W on L4+L5).
3. **Fused Reduce16 + Requant + Hardware SHA-256 (`fused_reduce16_requant_digest_v1_kernel`):** Reduces 16 partials per element, stages `int8` outputs in bank-conflict-free padded SMEM `sy[32][129]`, and runs 9-block SHA-256 with 10-round `DigestMidstate` and `__funnelshift_r`/`__byte_perm` (`40` regs, `0` spills).
4. **Macro-Batching & Graph (`tpow_solver.cu`):** `kBatchUnits = 15,840` (`M = 253,440` rows = exact multiple of `256` and `192` = `160.000` cluster waves), static `cudaGraphExec_t` capturing `L0->L1->L2->L3->Fused(L4+L5)`, cuBLASLt fallback for `tpow-tiny`, `cudaDeviceScheduleBlockingSync`.

## Verified Same-GPU Paired Benchmark (Modal H100 80GB SXM5, `2^22` Units, `n=4` Each)
| Comparison (Alternating `A-B-B-A-A-B-B-A`, `AUDIT=PASS`) | Launch Seed (`3134e0c`, Iter 11) | Hybrid Champion | Paired Delta |
|---|---:|---:|---:|
| **Median Effective INT8 TOPS** | `1,402.829` | **`1,421.502`** | **`+133.1 bips` (`+1.33%`)** (4/4 sweep) |
| **Median Energy Efficiency (`TOPS/W`)** | `1.9807` | **`2.0135`** | **`+165.2 bips` (`+1.65%`)** |
| **Isolated `L4 + L5` Tail** | `1,388.70` / `1.9301` T/W | **`1,529.99` / `2.1156` T/W** | **`+10.17%` TOPS / `+9.61%` TOPS/W** |
