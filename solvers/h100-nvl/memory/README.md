# H100 NVL: 100% Pure Custom PTX Hopper Solver Notes (`tpow-gpu-pow`)

## Architecture (`solvers/h100-nvl/`)
100% pure custom PTX Hopper (`sm_90a`) for `TPoW-v1` — **zero CUTLASS headers**, **zero `-lcuda` dependency** (`cuTensorMapEncodeTiled` via `cudaGetDriverEntryPoint`), compiles in `13.6 s` into a `4.27 MiB` binary, `0` register spills (`LDL=0, STL=0` across all 5 custom kernels):

1. **L0 Embed (`64 -> 4096`, `embed_3wg_192x256x64_kernel`):** `3-WG SwapAB 192x256x64`, `Cluster<2,1,1>` `2x` TMA multicast on `X0`, `SWIZZLE_64B`, 4-stage tile prefetch, zero-SMEM `4x4` butterfly + `PRMT` + `STG.128.WT` (`164` regs, `0` spills).
2. **L1..L3 Hidden (`4096 -> 4096`, `hidden_3wg_192x256_mcast_kernel<2,1,0,false>`):** `3-WG SwapAB 192x256x128` (`-33%` `X` TMA/SMEM/L2 energy/MAC vs `128x256`), `Cluster<2,1,1>` (`66` clusters = `132` SMs, `-20.6%` L2 traffic), 4-stage `224 KiB` SMEM ring, cross-tile TMA prefetch, Uniform Register descriptors, `12`-thread elected `mbarrier.arrive.shared::cluster`, hardware-sleep `try_wait.parity`, zero-SMEM butterfly epilogue (`1` `IMAD`/elem via `b_adj = b * Q_MUL`), `L2_64B` (`162` regs, `0` spills, `91.95%` TC active).
3. **Fused L4 + L5 Head (`4096 -> 4096 -> 32`, `hidden_3wg_192x256_mcast_kernel<2,1,0,true>`):** Eliminates `2.08 GB/batch` (`550 GB/trial`) of `act[4]` HBM3 round-trips and `HeadGemm` completely. In-register `32x mma.m16n8k32` against pre-permuted `128 KiB` `W5_packed` (reusing dead `acc[0..15]` -> `168` regs, `0` spills) + zero-atomic coalesced `P5[16, M, 32]` (`93.72%` TC active).
4. **Fused Reduce16 + Requant + SHA-256 (`fused_reduce16_requant_digest_v1_kernel`):** Bank-conflict-free padded SMEM `sy[32][129]` + 10-round `DigestMidstate` + `__funnelshift_r`/`__byte_perm` (`40` regs, `0` spills).
5. **Batching & Graph (`tpow_solver.cu`):** `kBatchUnits = 15,840` (`160.000` exact cluster waves on `66` clusters), static `cudaGraphExec_t`, dynamic `active_rows` tail handling, cuBLASLt fallback for `tpow-tiny`, `cudaDeviceScheduleBlockingSync`.

## Verified Same-GPU Paired Benchmarks (Modal H100 80GB SXM5, `2^22` Units, `n=4` Each)
| Comparison (`A-B-B-A`, `AUDIT=PASS`) | Ref TOPS | Pure-PTX TOPS | Delta TOPS | Ref TOPS/W | Pure-PTX TOPS/W | Delta TOPS/W |
|---|---:|---:|---:|---:|---:|---:|
| **vs Live Launch Seed (`3134e0c`, `1,046.981` NVL)** | `1,381.701` | **`1,441.592`** | **`+433.5 bips` (`+4.33%`, 4/4)** | `1.9553` | **`2.0478`** | **`+473.3 bips` (`+4.73%`)** |
| **vs Hybrid `L0-L3` CUTLASS + Fused `L4+L5`** | `1,409.421` | **`1,451.872`** | **`+301.2 bips` (`+3.01%`, 4/4)** | `1.9913` | **`2.0561`** | **`+325.4 bips` (`+3.25%`)** |
