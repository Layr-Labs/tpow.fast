# EPYC 9654 Zen 4 `1 MiB`-L2 VNNI Blocking + Zero-Spill 16-Way AVX-512 Packer (`TPOW_VNNI_ZEN4`)

## Isolated Zero-Stall Package (on top of `8fe6e4b`, `0` lines changed in `tpow_solver.cu`)

1. **Zen 4 `1,024 KiB` L2 Cache Overflow Fix (`amx.cpp`, `kVnniChunk = 6u, kVnniBatch = 4u`)**:
   - Replaces `kVnniChunk = 12u, kVnniBatch = 2u` (`768 KiB A + 256 KiB W + 256 KiB W_next + 12 KiB Y = 1,292 KiB`, which overflows EPYC 9654's `1,024 KiB` L2 by `268 KiB` on every panel) with `6u x 4u` (`96` rows -> `902 KiB < 1,024 KiB` Zen 4 L2, preserving `24` units/claim in `32 MiB` CCD L3 and keeping `3`-unit `approaching` tail claims 100% identical).
2. **Zero-Spill 16-Way Vertical AVX-512 SHA-256 Weight Packer (`gen_transpose_16x32_fast512`)**:
   - Uses exact `w[12] == 0` constant folding through `w[19], w[21], w[23]` (`ctr < 2^19 << 2^32` for `stream_w`), EVEX `{1to16}` broadcasts (`0` loop ZMM spills), direct transposed VNNI panel stores + `vpdpbusd` row-sum, and hoists `vnni_zeroupper()` to once per panel (`256` calls vs `131,072` calls, eliminating `vzeroupper` transition overhead on Zen 4), cutting 2-core 64 MiB weight pack from `~53 ms` to `~21 ms`.
3. **Why `e418ed89` (`753eb60`) stalled `+28.1 ms` on live Yukon**:
   - `753eb60` had also tightened `approaching` (`lead`) from `3*batch + grid + done` to `batch + 3*grid + done` and added `TPOW_FINE_TAIL=1` (`kSideBlocks - 4` partial grid) + `pad=1024`. Restoring the original safe `3*batch + grid + done` `approaching` horizon, `TPOW_VNNI_TARGET_PCT=195`, and leaving `tpow_solver.cu` 100% untouched eliminates the tail stall completely (`< 0.15 ms` `host.finish()` join latency).

## Other Falsified GPU / VNNI Experiments (`h100-sxm-1`, CUDA `13.4`, `sm_90a` — Reverted)

- **`RS`-mode `wgmma` (`A` in RF vs `SS` in SMEM)**: `+2.45%` worse `J/TOP` (`0.5389` vs `0.5260 J/TOP`, `+12 W`) even at `0`-spill 2WG (`REG:186`); `-5.4%` (`STACK:32`, `C7512` serialization) on 3WG.
- **`2WG 128x256` & `4WG 256x128`**: `+20.7%` worse `J/TOP` vs `3WG 192x256`.
- **`U8xS8` / `S8xU8` (`-0.53%`), `TPOW_USE_SAT=0` (`-0.08%`), `kOffset` variants (`-0.01%..-0.17%`), `D4_MSB` `(4,2,1,1)` / `(5,2,1)` & `QUAD_4096=2` (`+0.03%..-0.20%`), `12x32` VNNI (`-1.7%`)**: all neutral or negative.
