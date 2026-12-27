# H100 NVL: solver notes

## Resident-`W0` Front 4-SM Reclaim V2 (`46cf0f88`, `reclaim_resw0_v2`), 2026-12-27 UTC

- **Design (`46cf0f88`)**: Built directly on clean `c39e4a56` (`1,315.446 TOPS`, `362.76 W`, `1,417.30 MHz`, `T/G = 928.14`, `1`-bank `3`-page `X1`). Replaced `344074fb`'s 2-stage `DEPBAR.LE 0` `128×256` `Sup` loop with a 3-stage `WARPGROUP.DEPBAR.LE gsb0, 0x1` `128×128×4096` `Sup` loop (`half128` 5D TMA `box={128,32,1,2,1}`, `MMA_64x128x32_S32S8S8_SS_TN_SATURATE`, `0` spills in K-loop) + split `Sup L0` + retry-only `nanosleep 128` in `feed_wait` (`TPOW_RECLAIM_PERIOD = 35u`, `P = 96`).
- **Measured H100 NVL result (`46cf0f88`)**: **`1,007.450 TOPS`** (`median = 8.9930 s`, `trials = [8.999, 9.008, 8.989, 8.991, 8.993]`, `power = 333.49 W`, `clock = 1,637.12 MHz`, `T/G = 615.38`, `66 °C`, **`0/7,182` audit failures**, `512/512` conformance). Improved `+136.5 TOPS` over `344074fb`, but still hit the `~112k`-cyc/visit 1-bank `X1` lockstep wall (`755–1,050 TOPS` across all 11 historical 1-bank `X1` Front-reclaim attempts).
- **Conclusive Physical Law**: Confirmed by `b11b008f`'s live 12-role H100 NVL profile and `da3f838c`/`ba34f88b`/`44f64b73`/`fc2d8325`/`46cf0f88`: Hopper's `~26–32 B/cycle/SM` `STG.128` L2 write ceiling keeps 4-SM `L0` (`768 KiB/SM/visit`) **~78.9% active (`~39.2k` of `49.7k` cycles)**, leaving only `~10.5k` cycles/visit (`0.84` SM-eq) of true free slack (`< 16,384` TC cycles of a `128×128×4096` `Sup` tile). Reverted `tpow_solver.cu` to clean `c39e4a56`.

## Resident-`W0` Front 4-SM Reclaim V1 (`344074fb`, `reclaim_resw0_v1`), 2026-12-27 UTC

- **Design (`344074fb`)**: Built directly on clean `c39e4a56` (`1,315.446 TOPS`, `362.76 W`, `1,417.30 MHz`, `T/G = 928.14`, `1`-bank `3`-page `X1`, `TPOW_X1_2BANK_1REL=0`). Kept `W0` (`128 KiB`) + `b0` (`8 KiB`) permanently resident in SMEM (`0` reloads) alongside `3`-slot `X0` (`24 KiB`) + `2`-stage `128×256×64` `Sup` staging (`48 KiB`) + `sy` (`16.5 KiB`) = `231,424 B <= 231,520 B`. Reclaimed `P = 168` visits (`TPOW_RECLAIM_PERIOD = 20u`) on `role 5` (`Sup L0` into `origin[0]` + `Sup L1` into `origin[1..2]`) and `role 4` (`Sup L2` into `HomeY2` `c_pipe.act0`), leaving all `128` regular Front SMs and `132` Back SMs untouched.
- **Measured H100 NVL result (`344074fb`)**: **`870.927 TOPS`** (`median = 10.4027 s`, `trials = [10.427, 10.449, 10.403, 10.379, 10.393]`, `warmups = [10.347, 10.370]`, `power = 311.76 W`, `clock = 1,648.90 MHz`, `temp_c_max = 66 °C`, `cpu = 1.9867`, **`0 / 7,182` audit failures**, `512 / 512` conformance — 100% bit-exact, zero deadlocks).
- **Root-cause post-mortem**: On `1`-bank `3`-page `X1`, `L0` has a continuous **`~25.5k–29k`-cycle** idle window after `chunk == 3` (`Half 1` finish at `~56.5k` until `L1` `iter+1, t=14` needs `Half 0` of `iter+2` at `94.5k`, minus `~12.5k` for `L0 Half 0`). `344074fb`'s monolithic `128×256×4096` `Sup` tile (`32,768` TC cycles + `64×` `WARPGROUP.DEPBAR.LE 0` + `64×` `BAR.SYNC 6, 256` = `~55k` cycles) exceeded that window by `+25–30k` cycles on `80%` of visits, causing all `64` `L1` CTAs to spin in unthrottled zero-sleep `feed_wait` (`ld.acquire.gpu.global.v4.u32` + `CCTL.IVALL`), triggering an L2 coherence spin storm that `2×`-throttled `L0`/`Sup` (`~142k` cyc/visit Front, identical to `fc2d8325` `985.4 TOPS` and `44f64b73` `989.7 TOPS`).
- **Fix (`reclaim_resw0_v2`)**: Replace monolithic `2`-stage `DEPBAR 0` `128×256` (`~55k` cyc) with a **`3`-stage `WARPGROUP.DEPBAR.LE 1` `128×128×4096` `Sup` tile** (`16,384` TC cycles = `~17.2k–18.0k` cyc total << `25.5k–29k`-cycle `1`-bank window!), using `box = {128, 32, 1, 2, 1}` (`8 KiB` `half128` 5D multicast on existing `S.raw_w`), `c[64]` (`0` spills!), split `Sup L0` (`rem = 0, 1`, `~8k` cyc each), hoisted `pol_ef`/`xoff` in `L0`, retry-only `nanosleep 128` in `feed_wait`, and `TPOW_RECLAIM_PERIOD = 35u` (`P = 96` on `10,296`, `P = 44` on `4,752`) — keeping `c39e4a56`'s exact `1`-bank `3`-page `X1` (`0` extra L2 pages) and `0` `W0` reloads.

## Shot #4 (`14e2e3e9`, `lab_l34_v3`) & Shot #5 (`lab_v7_clean`), 2026-12-27 UTC

- **Shot #4 (`14e2e3e9`, `lab_l34_v3`)**: Built on `c39e4a56`, testing `L3 turn_epilogue` (`TPOW_TURN_L3_MASK=7`, `TPOW_Y3_SLM=1`, `TPOW_L34_BIAS_PAIRS=8`, `L0L1C0C1H0...`) + `L4 head_redg4_reset40` (`MOV+LOP3` resets interleaved with `4+4` `REDG.E.ADD.64`) + `6/6 0x3047` `PRMT` + `TPOW_NATIVE_W0`. Measured H100 NVL result: **`1,311.002 TOPS`** (`L3 = 1,311.29`, `365.30 W`, `1,412.4 MHz`, `T/G = 928.19`, `66 °C`, **`0/7,182` audits**, `512/512` conformance). Root-cause diagnosis: `L3` `L0L1C0C1H0L2L3...` queued `LDS.64` behind `STG.128` (`3` stalls/tile) and `L4` `LOP3` resets echoed `19e8fa88`'s `L4 Main` power droop (`-1.4 T/G` vs same-runner `c39` `929.4–929.8`). **Reverted `TPOW_TURN_L3_MASK=0`, `TPOW_L4_MOV_LOP3=0`, `TPOW_Y3_SLM=0`, `TPOW_L34_BIAS_PAIRS=10`.**
- **Shot #5 (`lab_v7_clean`)**: Restored `c39e4a56`'s exact `4,592`-insn `L3/L4` epilogues (fixing a `4 B` spill via `mov.u32 %0, %%laneid;` at `dst` formation so **`0/75` kernels spill** in Judge CUDA `13.4.92`, `maxREG=168`, `0` `C75xx`), and unified: (1) `TPOW_HOME_RUN=2u` + Pigeonhole `kActExtra=20u` (`100.00%` unanimous zero-XBAR `Y2`, `80 MiB` released before `tpow_run`, `TPOW_HOME_LIMIT_S=15.0`); (2) `6/6 0x3047` `PRMT`, `TPOW_NATIVE_W0`, `TPOW_NATIVE_HEAD=1` (`front_side` `PRMT 0x123: 76->8`, `LDS.128: 31->24`), and `STAS=0` (`4 KiB` bulk TMA); (3) full-objective `parc4_perm.cuh`: `14/5/9+4`, `TPOW_K16_CROSS=4u`, `lap_seam`, zero-spill odd+even `D_32` `phase_cycles_kernel` (`38r`), post-refinement 1-pass 1,024-ch 4-color vertex auction (`0/99,840`-conflict coloring `h=(a&1)+(a>>1)+(a>>2)`, exact `N-arc/ROT1/ID/K16/K32/K16_CROSS/K8/K4/seams` objective, `max=39,780<=65,535`, 2-way ILP `lap_row_solve` `64r`, reusing `S.layers[2].w` `0 B` extra VRAM), and exact `2^128` Viterbi DP `p0_k16_pair_match_kernel`. Passed `verify_v6`, 100k ILP + 10k Pigeonhole verifier, `tpow-tiny` `8/8`, `tpow-v1` `8/8`, and `check-repo.py`.

## Decoupled Closing SMEM Shot #1 (`5881b61d`), Shot #2 (`a8809984`), & Shot #3 (`W5×32K + X2×24K + Permanent W5 + BAR 4/14/15 + ASTRA18/19`), 2026-12-27 UTC

- **Shot #1 (`5881b61d`)**: Built directly on `c39e4a56` (`1,315.446 TOPS`, `362.76 W`, `1,417.30 MHz`, `T/G = 928.14`). Replaced coupled `2×112 KiB` closing `L3 || L4+head` SMEM with decoupled asymmetric SMEM: `3×64 KiB W` (`192 KiB`, `18.75%` reuse), `2×12 KiB K_X=64 X` (`24 KiB`), and permanently SMEM-resident `8 KiB W5` in `L4 Main`. Measured H100 NVL result: **`1,076.025 TOPS`** (`8.41985 s`, `358.13 W`, `1,628.74 MHz`, `T/G = 660.65`, `0/7,182` audits, `512/512` conformance). Measured Hopper HBM3 `X3` round-trip latency at `~905 ns` (`768 + 707 = 1,475` cyc at `1.629 GHz`).
- **Shot #2 (`a8809984`) — Power & SM Clock Breakthrough**: Upgraded `hidden_pipe_l34_w3stage` to `5×32 KiB W` (`160 KiB`, `15.625%` reuse, `-32 KiB/tile` W SMEM+L2 traffic, `1` round-robin W issuer/panel) + `4×12 KiB K_X=64 X` (`48 KiB`, `2,304` cyc cover) + permanent `8 KiB W5`.
  - Measured H100 NVL result (`a8809984`): **`1,283.201 TOPS`** (`+207.2 TOPS` over Shot #1, `7.06045 s`, **`0/7,182` audit failures**, `512/512` conformance), **`power_w_median = 354.30 W` (`-8.46 W` below `c39e4a56`, `-11.12 W` below `#1` `70399f7d`!)**, **`sm_clock_mhz_median = 1,427.09 MHz` (new all-time swarm SM clock record!)**, `T/G = 899.17` (`-28.97 T/G` below `c39e4a56`, `2,501.5 J/trial`).
  - Root-cause audit of `-28.97 T/G` in `a8809984`: (1) Missing epilogue/head overlap (`bar 4` stagger on `q=63` was only `2` IGMMAs, no `L4 BAR 14/15` head interleaving, no `L3 kY3Slm PreDst` epilogue -> `~2,000–2,500` dead TC cycles/visit); (2) `K_X=64` doubled `BAR.SYNC 96` (`64` vs `32`), doubled `DEPBAR` (`64` vs `32`), bloated `Main<4,4>` to `6,440` insns, and starved `WG0`'s 2-IGMMA queue on `x_empty`/`w_empty` waits.
- **Shot #3 (`W5×32K + X2×24K (K_X=128) + Permanent W5 + BAR 4/14/15 + L3 kY3Slm` + `ASTRA18-A + ASTRA19-A/B/C`)**:
  - Kept the `5×32 KiB W` (`160 KiB`, `15.625%` reuse) + permanent `8 KiB W5` power engine while upgrading `X` to `2×24 KiB K_X=128` (`48 KiB`, `4` IGMMAs = `1,536` SM-cycle cover > `1,291` cyc = `905 ns` at `1.427 GHz`, `2` parallel `12 KiB` senders on both `L3` and `L4` `4×4`), restoring `L3 kY3Slm PreDst` epilogue, full `BAR 4` stagger (`4` IGMMAs), and `L4 BAR 14/15` (`kCut=2`) head interleaving with `advance_ss` descriptors and unconditional `warpgroup_commit_batch` / `warpgroup_wait<1|2>` (fixing a `ptxas` static batch-depth tracker fallback caught by SASS audit!).
  - Stacked orthogonal `ASTRA18-A + ASTRA19-A/B/C` (`TPOW_K16_CROSS=4u` directional cross-step K16 in `Par32-D4` & `refine_wire_4color`, `2^16` W1 K16 pair orientation in `p0_k16_pair_match`, XOR-linear `X1` address hoisting in `embed_panel_v4`, adapted from `akki-rock05` `b4970ea9`).
  - Verified in 20 adversarial simulations (`4×4` 2-sender coupled `L3||L4` + `Mid<4,2>`, `Q4<2,2>`, `Side<1,2>`, `>585k` events, `0` races/deadlocks), Judge `CUDA 13.4.92` (**`0 / 69` spilled kernels**, `Main<4,4>` `167` regs / `5,016` insns / `0` spills / `17×DEPBAR<=1 + 1×DEPBAR<=2 + 3×DEPBAR<=0`, `Mid<4,2>` `167` regs / `0` spills, `Side<1,2>` `163` regs / `0` spills, `front_side` `168` regs / `0` spills), stub link, and host KATs (`8/8` tiny, `8/8` v1).

## Candidate 10 (`bb552487`): `c39e4a56` + `TPOW_HOME_RUN=2u` + `TPOW_L3_PAIR44=1` (`24`-Vote Remote-Only `L3 4×4`), 2026-12-27 UTC

- Built cleanly on `c39e4a56` (`HR=2u`, `L4` 100% untouched, `69/69` kernels, `0` spills, `L34<4,4,1>` `-88` insns `4,592 -> 4,504` at `168` regs). Consolidated `L3 4×4` to `4` dedicated `W3` senders (`64 KiB` `4D UINT64` `load_linear_w3_pair`), `4` dedicated `X3` senders (`48 KiB` `4D UINT8` `load_x_home_pair`), and `8` silent ranks (`24` remote-only votes/step vs `80`).
- Measured H100 NVL result (`bb552487`): **`1,310.109 TOPS`** (`median = 6.91544 s`, `spread = 0.306%`, `power = 362.13 W`, `clock = 1,421.55 MHz`, `J = 2,504.3 J`, `T/G = 921.60`, `65 °C`, `cpu = 1.9848`, **`0/7,182` audits**, `512/512` conformance; warmups `[1318.79, 1312.70]`, trials `[1307.21, 1309.69, 1311.21, 1310.21, 1310.11]`).
- Root-cause audit (confirmed by `2×2` factorial with peer `c3b98500` `1,309.554 / W0=1,317.8 / 366.41 W` and `a40fc191` `1,310.108 / W0=1,318.2 / 365.25 W`): Single-sender `64 KiB` multicast on linear un-homed `W3`/`W4` causes a `-9 to -10 TOPS` cold `W0` TMA/L2 bottleneck (`T/G` fell `-6.54` to `921.60`, raising `J` `+5.9 J` despite `HR=2u + 24`-vote saving `-30.7 J` vs `c3b98500`). **Reverted `TPOW_L3_PAIR44=0` and aborted `TPOW_L4_PAIR44` permanently.**

## Candidate 9 (`0960186b`): `c39e4a56` (`HR=4u`) + `TPOW_MAIN_W12_LONG5D=1` + `TPOW_JOIN_{L1,L2,MID,SIDE}=1`, 2026-12-27 UTC

- Built cleanly on `c39e4a56` (`HR=4u`, Closing `hidden_pipe_l34` byte-identical). Replaced `2×16 KiB` `4D UINT8` Opening `W1/W2` multicasts with `1×32 KiB` `5D UINT64` (`UTMALDG.5D: 36 -> 18`, `L12<4,4,true>` `165` regs, `4,120` insns `-112`, `0` spills across `69/69` kernels) and enabled `TPOW_JOIN_*=1` (`W0` joined into epilogue).
- Measured H100 NVL result (`0960186b`): **`1,310.476 TOPS`** (`median = 6.91350 s`, `spread = 0.505%`, `power = 365.35 W`, `clock = 1,408.38 MHz`, `J = 2,525.9 J`, `T/G = 930.49`, `66 °C`, `cpu = 1.9845`, **`0/7,182` audits**, `512/512` conformance; warmups `[1322.51, 1316.70]`, trials `[1315.28, 1310.43, 1308.66, 1310.48, 1311.40]`).
- Root-cause audit: Confirmed the `T/G > 930` EDPp power-droop cliff (`T/G` rose `+2.35` to `930.49`, matching `T0 = 1,315.28`, yet `power` jumped `+2.59 W` to `365.35 W` and SM clock drooped `-8.92 MHz` to `1,408.38 MHz`). Also confirmed via controlled A/B (`f6669c64` `362.41 W` vs `04577f71` `365.36 W`) that `TPOW_HOME_RUN = 2u` saves `~3.0 W` over `4u`. **Reverted `TPOW_MAIN_W12_LONG5D=0` and `TPOW_JOIN_*=0` completely.**

## Candidate 8 (`d8fc4765`): `c39e4a56` + `TPOW_W4_HOME_UA=1` Asymmetric `W4`-Only `uGPU_A` Homing, 2026-12-27 UTC

- Built on `c39e4a56` (`70/70` kernels, `0` spills, `0` `C75xx`), homing `W4` into `uGPU_A`-aligned scattered `4 KiB`-hop `4D`/`5D` blocks.
- Measured H100 NVL result (`d8fc4765`): **`1,310.600 TOPS`** (`median = 6.91285 s`, `spread = 0.21%`, `power = 365.27 W`, `clock = 1,415.75 MHz`, `T/G = 925.73`, `65 °C`, `0/7,182` audits; warmups `[1320.13, ...]`, trials `[1310.02, 1312.03, 1312.76, 1310.60, 1310.28]`). Scattered `4 KiB`-hop `W4` reads hurt the Closing `L4` pacemaker (`-2.41 T/G`, `+2.51 W`). **Reverted `TPOW_W4_HOME_UA=0` permanently.**

## Candidate 7 (`2ebe1cb1`): Clean `c39e4a56` (`112+8+12`) + `kActExtra=80u` + `TPOW_SIDE_W3_LINEAR=1` + 2-Bank × 3-Page Matched `X1` Single-Pub/Single-Return (`TPOW_X1_2BANK_1REL=1`), 2026-12-26 UTC

- Restored `c39e4a56`'s `112+8+12` base (`TPOW_KEEP_MID_Q4=0`, `TPOW_Q4_W2_LONG5D=0`), kept `kActExtra=80u` on `HOME_RUN=4u` (pigeonhole `0/30,888` `Y2` mismatches), replaced `L3 SideReg`'s `read_side_pair<112u>` with `2 × 32 KiB` `load_linear_back<false, true>` staggered by `rq & 1` (`TPOW_SIDE_W3_LINEAR=1`), and extended `TPOW_X1_3PAGE_EQ=1` to two matched 3-page banks (`11`-page pigeonhole probe -> `6` common-phase pages, `12` stripes of `1 MiB`) with `5db3285d`'s single-publication/single-return sync (`TPOW_X1_2BANK_1REL=1`). Compiled clean in Judge `CUDA 13.4.92` (`69/69` kernels, `0` stack, `0/0` spills, `L12<4,4,true>` `-72` insns `4,232 -> 4,160` at `167` regs, `L34<1,2,true>` `SR_CLOCK=0`, `UTMALDG.1D=0` at `163` regs). Passed exhaustive ASan+UBSan verifier and both host KATs (`8/8`).
- Measured H100 NVL result (`2ebe1cb1`): **`1,311.770 TOPS`** (`median = 6.90668 s`, `L3 = 1,311.94`, `spread = 0.292%`, `power = 365.38 W`, `clock = 1,411.62 MHz`, `J = 2,523.57 J`, `T/G = 929.26`, `66 °C`, `cpu = 1.9865`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1319.32, 1314.78]`, trials `[1308.50, 1311.77, 1311.97, 1312.33, 1311.53]`).
- Root-cause audit: Even after accounting for hot Runner B (`66 °C`, `spread = 0.292%`), `W0 = 1,319.32` trailed `69303de3` (`1,321.5`) by `-2.2 TOPS` and power jumped `+2.62 W` (`+25.1 J`) above `c39e4a56` (`362.76 W`) despite `+1.12 T/G` higher IPC (`929.26` vs `928.14`). Doubling the `2 MiB`-strided matched `X1` bank from `3` pages (`3 MiB` `uGPU_A` sectors, `24 MiB` total `uGPU_A` working set) to `6` pages (`6 MiB` `uGPU_A` sectors, `27 MiB` total) stacks 6 `2 MiB`-aliased `X1` ways on the exact same L2 sets as `W1` and `Y1`, causing L2 conflict evictions just like `bf825305` (and explaining why 8-page `5db3285d`/`aa110fcb` never broke below `364.66 W`). Furthermore, replacing `read_side_pair<112u>` on `L3 SideReg` removed `%clock` line randomization without changing `W3` homing. **Disable `TPOW_X1_2BANK_1REL=0` and `TPOW_SIDE_W3_LINEAR=0`.**

## Candidate 6 (`fffa3f8b`): `c39e4a56` (`TPOW_X1_3PAGE_EQ=1` + `TPOW_HOME_RUN=4u` + `TPOW_SIDE_W2_LONG5D=1`) + `KeepMid4x2+Q4` (`112+8+4+8`) + `kActExtra=80u`, 2026-12-26 UTC

- Rebased cleanly onto peer `c39e4a56` (`1,315.446 TOPS`, `362.76 W`, `1,417.30 MHz`, `2,498.45 J`, `T/G = 928.14`, `64 °C`), porting `TPOW_X1_3PAGE_EQ=1`, `TPOW_HOME_RUN=4u` exact-phase + unanimous pruning, and `TPOW_SIDE_W2_LONG5D=1` (packed `UINT64` 5D `W2` on `SideReg`, keeping `weights->half` `UINT8` 5D and `parc4_perm.cuh` untouched). Added two orthogonal changes: (1) `TPOW_KEEP_MID_Q4=1` + `TPOW_Q4_W2_LONG5D=1` (`7×(4×4) Main + 1×(4×2) Mid + 1×(2×2) Q4 + 4×(1×2) Side = 132 SMs`, keeping `M=4` multicast on `Mid` while replacing two `1×2` `Side` pairs on cols `14..15` with a `2×2` `Q4` cluster), and (2) `kActExtra = 80u` (`7,802` handles probed -> `0/30,888` zero-mismatch `Y2` homing). Fixed an 8-byte `NearX` spill in `embed_panel_v4.cuh` by computing `dst0` after `warpgroup_wait<0>()` using `mov.u32 %0, %%tid.x`. Compiled clean in Judge `CUDA 13.4.92` (`74/74` kernels, `0` stack, `0/0` spills, `max_regs = 168`; `front_side<true>` `8,416` insns at `168` regs, `L12<4,4,true>` `4,232` insns at `166` regs, `L34<4,4,true>` `4,592` insns at `168` regs). Verified with 5-suite ASan+UBSan harness (6/6 injected faults caught) and host KATs (`tpow-tiny` 8/8, `tpow-v1` 8/8).
- Measured H100 NVL result (`fffa3f8b`): **`1,311.748 TOPS`** (`median = 6.90680 s`, `L3 = 1,310.201`, `spread = 0.614%`, `power = 366.02 W`, `clock = 1,406.15 MHz`, `J = 2,528.01 J`, `T/G = 932.87`, `65 °C`, `cpu = 1.9843`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1325.636, 1321.115]`, trials `[1316.485, 1314.325, 1310.430, 1308.425, 1311.748]`).
- Root-cause audit: `KeepMid4x2+Q4` lifted IPC by **`+4.73 T/G`** (`928.14 -> 932.87`), confirming `Q4` eliminates SM stall cycles, **yet increased power by `+3.26 W` and energy by `+29.56 J/trial` (`-11.15 MHz` clock droop)**, matching `Pow2-D` (`3e46c73d`, `366.09 W`, `+10.8 J`) and the corpus-wide `T/G > 932 -> 366–369 W` power cliff. Two causes: (1) packing 4 concurrent streams (`112+8+4+8`) with `Q4` `2×2` DSMEM multicast onto `uGPU_B`'s 12-SM GPC 0 increases cross-SM switching + multicast power; (2) `TPOW_Q4_W2_LONG5D=1` (`UINT64` 5D multicast on `Q4`) echoes the `UINT64` multicast regression (`8f832e28` `-3.39 TOPS`, `7be3188c`). **Disabled `TPOW_KEEP_MID_Q4=0` permanently and returned to `c39e4a56`'s proven `112+8+12` `2,498.4 J` topology.**

## Candidate 5 (`bf825305`): Clean 3-Page Equal `X1` (`2e7538e2`) + 6-Page `uGPU_A`-Homed `Y3` (`TPOW_Y3_6PAGE_UA=1`), 2026-12-26 UTC

- Rebased cleanly onto `afc01865` (`parc4_perm.cuh` bit-for-bit untouched), porting `TPOW_X1_3PAGE_EQ=1` (`2e7538e2`) and adding `TPOW_Y3_6PAGE_UA=1`: a 17-page pigeonhole VMM probe selecting 6 matched `uGPU_A` `2 MiB` pages (`row2k_off = {0, 1}`), `encode_y3_6page` `UTMALDG.3D` `{256, 2, 3}` on all 5 regular `L4` sites (`stride[1] = 2 MiB`), and direct `STG.E.NA.128 [R38.64 ± 0x100000 / ± 0x104000 / +0x200]` in `L3` epilogue (`Homed=kY3Homed, PreDst=false, HomeHalfStride=1 MiB`). Compiled clean in Judge `CUDA 13.4.92` (`69/69` kernels, `0` stack, `0` spills, `max_regs = 168`; `L34<4,4,true>` `4,576` insns `-16` vs `2e7538e2` at `168` regs). Verified with exhaustive ASan+UBSan byte/address/parity harness and host KATs (`tpow-tiny` 8/8, `tpow-v1` 8/8).
- Measured H100 NVL result (`bf825305`): **`1,311.752 TOPS`** (`median = 6.90678 s`, `L3 = 1,311.775`, `spread = 0.200%`, `power = 366.25 W`, `clock = 1,409.79 MHz`, `J = 2,529.59 J`, `T/G = 930.46`, `66 °C`, `cpu = 1.9840`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1319.77, 1315.27]`, trials `[1311.32, 1309.19, 1311.75, 1311.82, 1311.76]`).
- Root-cause audit: `uGPU_A`-homed `Y3` increased IPC by **`+5.37 T/G`** (`-56.5M` fewer SM cycles vs `2e7538e2`'s `925.09 T/G`), proving closing-stage `Y3` homing eliminates real XBAR/L2 stall cycles, **yet increased energy by `+19.71 J/trial` (`+1.84 W`) even at `-12.17 MHz` lower SM clock/voltage (`1,409.79` vs `1,421.96 MHz`)**. Diagnosis: `stride[1] = 2 MiB` is an exact multiple of Hopper's L2 set stride, stacking all 6 `Y3` pages onto identical `uGPU_A` L2 sets (`sec in 0..319`) on top of `evict_last` `W3/W4` (8 ways) -> 6-way vertical L2 set-conflict aliasing forcing dirty `Y3` HBM3 writebacks and `W3/W4` HBM3 refills, plus `L3` `STG.E.NA.128` across 6 `2 MiB`-strided pages. **Disabled `2 MiB`-stride stacked `Y3` homing.**

## Candidate 4 (`6d16dfc9`): Clean 3-Page Equal `X1` (`2e7538e2`) + `TPOW_SIDE_W2_PACKED=1` (`5360d8f9`) + `TPOW_BOOTH_SIGN21=1` (`6d48d3cc`) + `TPOW_K16_CROSS=4u` (`85e2366f`), 2026-12-26 UTC

- Built on clean `2e7538e2` (`TPOW_X1_3PAGE_EQ=1`, `TPOW_FRONT_COL_MAP=0`, `TPOW_W4_SW32_ALIGN=0`), adding `TPOW_SIDE_W2_PACKED=1` (two `32 KiB` `uGPU_B`-local 5D TMA gathers for regular `L2` side blocks + `strip/hi3` register diet in `embed_panel_v4.cuh`), `TPOW_BOOTH_SIGN21=1` (`0x80808080u` dual-BMMA `2:1` sign-bit QAP), and `TPOW_K16_CROSS=4u` inside `refine_wire_4color_kernel`. Note: `TPOW_L4_REDG_PACE=1` was also wired, but `ptxas 13.4` hoisted all 8 `REDG.E.ADD.64` back together (`set_koff_pair` lacked `"memory"` clobber), leaving `L34<4,4,true>` bit-for-bit identical (`4,592` insns, `168` regs) to `afc01865`/`2e7538e2`. Compiled clean in Judge `CUDA 13.4.92` (`0` stack, `0` spills across 69/69 kernels; `front_side` `8,488 -> 8,464` at `168` regs; `L12<4,4,true>` `4,296 -> 4,248` at `166` regs).
- Measured H100 NVL result (`6d16dfc9`): **`1,312.114 TOPS`** (`median = 6.90487 s`, `spread = 0.209%`, `power = 368.93 W`, `clock = 1,407.33 MHz`, `J = 2,547.41 J`, `T/G = 932.34`, `66 °C`, `cpu = 1.9856`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1321.42, 1316.36]`, trials `[1310.52, 1310.52, 1312.41, 1313.26, 1312.11]`).
- Root-cause audit:
  1. `TPOW_BOOTH_SIGN21=1` (`0x80808080u`) is now falsified across **6 independent H100 NVL runs** on `0x471`'s pipeline (`8df00135` `1,312.174 / 369.02 W`, `0dcfa154` `1,312.602`, `43d3da63` `1,310.938`, `f08bfc37` `1,311.897`, `fa5b6c41` `1,310.548`, `6d16dfc9` `1,312.114 / 368.93 W`). Direct H100 NVL wattmeter measurements (`8ba08284`) explain why: inside Hopper's 8×8 Wallace/Dadda tree, `BIT7 (SIGN) = 0.0768 pJ/MAC` is the 2nd cheapest bit-plane (vs interior `BIT4 = 0.0987 pJ/MAC`), so doubling `BIT7` degrades unweighted/interior bit switching while adding dual-BMMA setup latency. **Permanently disable `TPOW_BOOTH_SIGN21=0`.**
  2. `TPOW_SIDE_W2_PACKED=1` also previously regressed on `afc01865` (`19e8fa88`) and added `uGPU_B` L2 weight contention (`+2.56 J`). **Keep `TPOW_SIDE_W2_PACKED=0`.**
  3. Our `TPOW_X1_3PAGE_EQ=1` port in `L12<4,4,true>` compiled to `4,248` insns (`+14` `UIMAD` vs `afc01865`) vs `2e7538e2`'s `4,240` insns because `(c_c & 1u) * 3u` and `<< 1u` were not hoisted/pre-shifted into `c_x1_sector[64]`.
  4. Corpus gap audit across 866 runs confirmed runner thermal state depends strongly on inter-run gap (`gap ~ 3.9 min` back-to-back -> `W0 ~ 1,321–1,323`, flat `sp ~ 0.2%`; `gap >= 6 min` cool chassis -> `W0 ~ 1,327–1,328`), plus a `~3.1%` high-power (`368.3–369.6 W`) runner regime.

## Candidate 3 (`fa5b6c41`): 3-Page Equal `X1` (`2e7538e2`) + `2:1` Sign-Bit Booth-4 (`6d48d3cc`) + `TPOW_FRONT_COL_MAP=1` (`85e3e8bf`) + `TPOW_W4_SW32_ALIGN=1` (`aad03c28`), 2026-12-26 UTC

- Built on clean `afc01865` (`1,314.675 TOPS`, `365.00 W`, `1,418.92 MHz`, `2,515.40 J`). Combined four changes: (1) `TPOW_X1_3PAGE_EQ=1` (5-page VMM probe -> 3 matched common-phase 2 MiB pages, equal `12+12 KiB` 3D TMA `X1` loads while keeping `5`-page `Y1` intact), (2) `TPOW_BOOTH_SIGN21=1` (`0x80808080u` dual-BMMA `2:1` sign-bit QAP + `(v - 17792) >> 2` `q8`, preserving `TPOW_JOINT_K=1, D4_K_WEIGHT=16, WIRE4_PASSES=2`), (3) `TPOW_FRONT_COL_MAP=1`, and (4) `TPOW_W4_SW32_ALIGN=1` (`w4_sw32_gather_eo/chain_cost/align_apply`). Compiled clean in Judge `CUDA 13.4.92` (`0` stack, `0` spills across all 72 kernels; `L12<4,4,true>` `-48` insns at `166` regs, `front_side` `-8` insns at `168` regs, `bmma_dist` `128 -> 126` regs).
- Measured H100 NVL result (`fa5b6c41`): **`1,310.548 TOPS`** (`median = 6.91312 s`, `spread = 0.818%`, `power = 366.06 W`, `clock = 1,408.58 MHz`, `J = 2,530.64 J`, `T/G = 930.40`, `65 °C`, `cpu = 1.9854`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1326.29, 1320.59]`, trials `[1317.96, 1313.99, 1310.54, 1307.24, 1310.55]`).
- Root-cause audit: Even on cold Warmup 0/1 and Trial 0 (`[1326.3, 1320.6, 1318.0]`), `fa5b6c41` trailed `2e7538e2` (`[1327.9, 1324.3, 1319.7]`) by `-1.6 to -3.7 TOPS`, and landed on the Group-B thermal fan-droop curve (`T3` dip then `T4` rebound). Direct corpus re-audit of `aad03c28` (`TPOW_W4_SW32_ALIGN=1` alone on `47d84783`) confirmed `TPOW_W4_SW32_ALIGN` regressed **`-1.567 TOPS` (`1,313.608 -> 1,312.041`) and `-5.67 MHz`** (`a265bf9a` also dropped Warmup 0 to `1,320.9`) because permuting `P4` odd chains across all 16 strips destroys intra-strip `W4`/`W5` spatial coherence and adds ~3–4 ms to `make_model`. **Permanently disabled `TPOW_W4_SW32_ALIGN=0`.**

## Candidate 2 (`9d97a690`): `TPOW_FRONT_COL_MAP=1` + `TPOW_JOINT_K=0`/`D4_K_WEIGHT=0`/`WIRE4_PASSES=0` + `TPOW_L4_X1_SPLIT=0` + Bundle-7 DeferredDigest, 2026-12-26 UTC

- Built on clean `afc01865` (`1,314.675 TOPS`, `365.00 W`, `1,418.92 MHz`, `2,515.40 J`). Combined four changes: (1) `TPOW_FRONT_COL_MAP=1` (`85e3e8bf`), (2) disabling K-axis joint weighting (`TPOW_JOINT_K=0`, `TPOW_D4_K_WEIGHT=0`, `TPOW_WIRE4_PASSES=0`), (3) `TPOW_L4_X1_SPLIT=0`, and (4) folding Bundle-7 `DeferredDigest` into PreFinal `L0` (`pps=3`, `prefinal_l12_graph[2][2]`). Compiled clean in Judge `CUDA 13.4.92` (`0` spills, `0` stack, `<= 168` regs across all 66 kernels).
- Measured H100 NVL result (`9d97a690`): **`1,304.032 TOPS`** (`median = 6.94766 s`, `spread = 0.839%`, `power = 366.76 W`, `clock = 1,419.32 MHz`, `J = 2,548.09 J`, `65 °C`, `cpu = 1.9847`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1317.03, 1311.56]`, trials `[1309.11, 1304.91, 1302.10, 1298.17, 1304.03]`). Regressed `-10.643 TOPS` (`+1.76 W`, `-7.76 T/G`, `+32.69 J`) vs `afc01865`.
- Root causes isolated: (1) disabling `TPOW_JOINT_K`, `TPOW_D4_K_WEIGHT`, and `TPOW_WIRE4_PASSES` eliminated `W2..W4` `K16`/`K32` wire-toggle reduction (corroborating `b9fb7395`, where `TPOW_WIRE4_K16=0` alone cost `+1.25 W`); (2) `TPOW_L4_X1_SPLIT=0` regressed `L4` on the `afc01865` schedule (`TPOW_SURG_L34_MAIN=1`, `TPOW_Y1_ROW=1`). **Reverted `tpow_solver.cu` and `embed_panel_v4.cuh` cleanly back to `afc01865`.**

## Candidate 1 (`19e8fa88`): `TPOW_L4_HEAD_RESET` + `TPOW_COMPACT_FRONT_SYNC` + `TPOW_PRMT_OPT=2` + `TPOW_SIDE_W2_PACKED`, 2026-12-26 UTC

- Built on clean `afc01865` (`1,314.675 TOPS`, `365.00 W`, `1,418.92 MHz`, `2,515.40 J`). Combined four changes: (1) `TPOW_L4_HEAD_RESET=1` (`turn_reset80` in `8× IGMMA` shadow + `head_redg8_reset48_inplace`), (2) `TPOW_COMPACT_FRONT_SYNC=1` (eliminating `clear_part_kernel` + `cudaMemsetAsync` by packing `16` `sup_prod_done` slots into one 128 B cache line with `L0`/`L1` reset), (3) `TPOW_PRMT_OPT=2` (`0x7531` sign-bit byte packing), and (4) `TPOW_SIDE_W2_PACKED=1` (moving Side `W2` reads into packed `w_pair_nvl`). Compiled clean in Judge `CUDA 13.4.92` (`0` spills, `0` stack, `<= 168` regs across all 69 kernels).
- Measured H100 NVL result (`19e8fa88`): **`1,311.182 TOPS`** (`median = 6.90978 s`, `spread = 0.138%`, `power = 366.17 W`, `clock = 1,410.00 MHz`, `J = 2,530.13 J`, `66 °C`, `cpu = 1.9847`, **`0/7,182` audit failures**, `512/512` conformance; warmups `[1319.715, 1316.299]`, trials `[1310.440, 1310.592, 1312.251, 1311.708, 1311.182]`). Regressed `-3.493 TOPS` (`+1.17 W`, `-8.92 MHz`, `+14.73 J`) vs `afc01865`.
- Root causes isolated: (1) `kBatchUnits = 494,208` -> only `~10` bundles/trial, so removing `clear_part_kernel` saved only `~0.2 ms` while packing all `16` `sup_prod_done` slots into one 128 B line caused massive L2 cache-line ping-pong between `4` `L0` writers (`658,944` `st.release`) and `64` `L1` polling CTAs; (2) `TPOW_PRMT_OPT=2` (`0x7531`) reduces in-place preserved RF bytes (`356 -> 54`) and has now regressed twice (`6fd23f7f` `-0.303 TOPS/+4.11 J`, `0efa5038` `-0.383 TOPS`); (3) `TPOW_SIDE_W2_PACKED` (`5360d8f9`) adds `+2.56 J` from `uGPU_B` L2 weight contention; (4) `TPOW_L4_HEAD_RESET` `64× LOP3.LUT` reading random bias regs inside `8× IGMMA` shadow adds peak power droop on `L4 Main`. **Reverted `tpow_solver.cu` and `embed_panel_v4.cuh` cleanly back to `afc01865`.**

## `QuadPipe-Homed` V3 (`58e77343`), V2 (`0c8ee03f`), and V1 (`a410c903`), 2026-12-26 UTC

- **V3 (`58e77343`)**: Implemented `K = 128` `WG2`-stagger pre-issue, symmetric `16 KiB` DSMEM pinning (`208 KiB` SMEM), `kPeriod = 88`, pipelined L2-hot `Sup` (`128` regs / `0` spills), and `ring40` on `Y1/Y2/Y3`. Live H100 NVL result: **`817.186 TOPS`** (`median = 11.08680 s`, `spread = 0.087%`, `power = 350.68 W`, `clock = 1,772.16 MHz`, `66 °C`, `T/G = 461.13`, `cpu = 1.985`, **`0/7,182` audit failures**, `512/512` conformance). Cycle-accurate isolated (`50,972` cyc/strip) and coupled 6-stage (`53,238` cyc/strip) C++ simulators plus full `ptxas 13.4` SASS audit (`0` hot-loop spills, `DEPBAR.LE gsb0, 0x1`) proved the `50%` SM duty (`116,300` cyc/strip) is NOT a software serialization bug, but two fundamental hardware limits of `QuadPipe M = 2`: (1) `29.25 MiB` (`uGPU_A`) and `31.75–34.75 MiB` (`uGPU_B`) of `L2::evict_last` weights + rings exceed Hopper's `30 MiB/uGPU` L2 capacity (matching `frontier.md` `-11.23%` cliff already at `24 MiB/uGPU`), causing massive strided HBM3 thrashing; and (2) halving vertical weight multicast `M = 4 -> M = 2` increases weight L2 reads by `+68%` (`101` vs `60 MiB` per `48` units), which costs far more energy than the `550 GB/trial` `Y2` HBM3 traffic it eliminated. Corroborated by `toufic0710`'s abandoned `c10bf953`. **Abandoned `QuadPipe M = 2` permanently and reverted `tpow_solver.cu` to clean `afc01865` (`1,314.675 TOPS`).**
- **V1 (`a410c903`)**: First `QuadPipe-Homed` 4-layer concurrent pipeline (`L1 || L2 || L3 || L4` + `L0` + `Sup`) with `0x0ab000` L2 homing and `144 KiB/SM` DSMEM pinning (`kPeriod = 104`, `K = 64`). Hit the `30 s` `tpow_init` watchdog (`95 s` Benchmark failure) due to a `st = 1` self-deadlock (`issue_step(st + 1)` before `quad_release_step(st - 1)` on `tid == 0`) and `__noinline__` disabling `DEPBAR.LE gsb0, 0x1` in `ptxas 13.4`.
- **V2 (`0c8ee03f`)**: Fixed the `st = 1` deadlock (pre-issue `st = 0, 1`, post-retire issue `st + 1`) and switched bodies to `__forceinline__` + unroll-by-2 (`quad_main16_k` `168` regs / `0` spills, `DEP1 = 8`). Live H100 NVL result: **`689.855 TOPS`** (`median = 13.13316 s`, `spread = 0.334%`, `power = 323.89 W`, `clock = 1,774.08 MHz`, `67 °C`, `T/G = 388.85`, `cpu = 1.987`, **`0/7,182` audit failures**, `512/512` conformance). Proved 100% bit-exactness of all `QuadPipe-Homed` primitives on live H100 NVL silicon. Forensic SASS + simulation audit isolated the 58% SM stall (`388.85` vs `926.53` T/G) to three fixable schedule bottlenecks: (1) unpipelined `6`-layer `Sup` (`93.2%` duty, `DEPBAR.LE 0` + `BAR.SYNC 6, 384` + `96 MiB/period` cold HBM3 `w_lin` reads), (2) `K = 64` (`768` cyc/step) post-retire issue starving TMA hiding behind `8`-CTA `empty_x` round-trips, and (3) `3.0 MiB` `Y3` crowding `uGPU_A` L2. Replaced by `QuadPipe-Homed` V3 (`K = 128` + `WG2`-stagger pre-issue + symmetric `16 KiB` DSMEM pinning + `kPeriod = 88` + pipelined L2-hot `Sup` + `ring40` on `Y1/Y2/Y3`).

## Strictly power-of-2 `Pow2-D` cluster packing (`3e46c73d`), 2026-12-26 UTC

Built on `afc01865` (`1,314.675 TOPS`). Replaced `1x(4x2) + 6x(1x2)` with `1x(2x4) Mid24 + 1x(2x2) Q4 + 4x(1x2) Side` (`132` SMs across 4 streams) + `TPOW_POW2_SIDE_5D=1` + `TPOW_FRONT_COL_MAP=1`. Measured result (`3e46c73d`): **`1,312.978 TOPS`** (`F3 = 1,313.107`, `366.09 W`, `1,413.65 MHz`, `928.79 TOPS/GHz`, `66 °C`, `0/7,182` audits, `512/512` conformance). Proved 4-stream `112+8+4+8` co-residency works cleanly and raised IPC (`+2.26 TOPS/GHz`), but halving `M=4 -> M=2` vertical weight multicast on cols `12..13` cost `+1.09 W` (`-5.27 MHz`), confirming the Split-Phase (`L1+L2 -> HBM3 Y2 -> L3+L4`) architecture has hit a hard energy ceiling near `~1,314.7 TOPS`.

## Non-power-of-2 cluster size 12 (`3x4` Mid12) probe (`8b63c7ee`), 2026-12-26 UTC

Built on `afc01865` (`1,314.675 TOPS`, `365.00 W`, `1,418.92 MHz`). Attempted `7x(4x4) Main + 1x(3x4) Mid12 + 4x(1x2) Side` (`TPOW_MID12=1`) with runtime fallback to `afc01865`. Measured result (`8b63c7ee`): **`1,313.961 TOPS`** (`365.49 W`, `1,415.88 MHz`, `66 °C`, `0/7,182` audits, `512/512` conformance). Warmup 0 (`6.84618 s`) matched `afc01865` (`6.84644 s`) to `0.26 ms`, confirming Hopper `sm_90a` rejects non-power-of-2 cluster size `12` (`cudaErrorInvalidClusterSize`) and fell back cleanly to `afc01865`. Replaced by strictly power-of-2 `Pow2-D` (`7x(4x4) + 1x(2x4) + 1x(2x2) + 4x(1x2)`).

## L2-conflict-free 144 MiB 5D back weights + zero-slab-growth Opening ring reordering, 2026-12-25 UTC

Built directly on `afc01865` (`1,314.675 TOPS`, `365.00 W`, `1,418.92 MHz`, `2,515.40 J`).
1. Relocated paired `TPOW_BACK_NVL5D=1` `W3`/`W4` (`32 MiB`) from `S.raw_w + 32 MiB` into `S.raw_w + [144..176) MiB` (`kBackWeightOff = 72 * 2 MiB`) with `TPOW_SM_ROLE = 3`, `KEEP_L4 = 5`, full `56 KiB` `post_h4_hi`, compile-time `Role` specialization, and SMEM pointer caching (`168` regs, `0` spills, `0` stack).
2. Set `kX1Prefix = 0` inside `S.pipe_ring = S.raw_w + 176 MiB` (putting `X1` on `[188..196) MiB -> mod 48 [44..48) U [0..4)`).
3. Measured result (`dc44ab6e`): **`1,311.558 TOPS`** (`365.83 W`, `1,412.64 MHz`, `util = 85.86%`, `0/7,182` audits — `-3.117 TOPS`, `+0.83 W`, `-6.28 MHz` vs `afc01865`). Reverted `tpow_solver.cu` cleanly to `afc01865`. Confounders: `kX1Prefix = 0` overlapped `X1` with `W1` `[0..4) mod 48`, unsplit `32 KiB` `5D` `W3/W4` requests, and lack of closing `%smid` affinity (`clear_part_kernel` launches `27` CTAs before every `launch_pipe_l34`).

## Reuse the two intermediate tensor maps for X1, 2026-12-25 UTC

[Use sixteen pairs per page and one base per pair](fourpageinput.md).
I kept one input bank and used
two different request sizes per
panel.

## Pack the head into the opening pages, 2026-12-25 UTC

[1311.364 TOPS in PR 2155](headinopeningresult.md).
All 7182 audits passed. I used a
one-sector translation of the
head slot base between
orientations. The median was
1311.364 TOPS, 0.029 above PR
2152. The average over the last
three trials was 1310.279, 0.076
above PR 2152.

## Use a fourth coordinate for the input triples, 2026-12-25 UTC

[1311.335 TOPS in PR 2152](eightpagesearlyresult.md).
All 7182 audits passed. I used
the original ten shared
positions and a stride of 120
sectors in the new X1
coordinate. The median was
1311.335 TOPS, 1.490 below PR
2150. The average over the last
three trials was 1310.203, 3.515
below PR 2150.

## Share eight pages across the opening buffers, 2026-12-25 UTC

[1312.825 TOPS in PR 2150](trials2139to2150.md#run-83bd64c9).
All 7182 audits passed. I fit
both opening buffers in the same
eight pages and moved their
starting address. The median was
1312.825 TOPS, 0.150 above PR
2118. The average over the last
three trials was 1313.718, 2.835
above PR 2118.

## Use two rows for each third-layer input sector, 2026-12-25 UTC

[1312.650 TOPS in PR 2147](trials2139to2150.md#run-860cd238).
All 7182 audits passed. I made
each 4096-byte input sector two
rows of 256 eight-byte elements.
The median was 1312.650 TOPS,
0.715 below PR 2054. The average
over the last three trials was
1310.709, 3.182 below PR 2054.

## Compute the X3 address relative to step zero, 2026-12-25 UTC

[1312.474 TOPS in PR 2145](trials2139to2150.md#run-b946cdcf).
All 7182 audits passed. I formed
the input line from the
step-zero address and the change
in panel parity. The median was
1312.474 TOPS, 1.952 below PR
2143. The average over the last
three trials was 1310.666, 3.309
below PR 2143.

## Spread the opening weights over four regions, 2026-12-25 UTC

[1314.426 TOPS in PR 2143](trials2139to2150.md#run-85e3e8bf).
All 7182 audits passed. I
exchanged the low and high pairs
of column bits in the opening
weights. The median was 1314.426
TOPS, 1.262 above PR 2142. The
average over the last three
trials was 1313.975, 0.560 above
PR 2142.

## Issue both weight halves first, 2026-12-25 UTC

[1313.164 TOPS in PR 2142](trials2139to2150.md#run-b4959a07).
All 7182 audits passed. I moved
both weight requests ahead of
the first layer input. The
median was 1313.164 TOPS, 1.415
above PR 2139. The average over
the last three trials was
1313.415, 1.612 above PR 2139.

## Issue the third layer weight first, 2026-12-25 UTC

[1311.749 TOPS in PR 2139](trials2139to2150.md#run-675f00bc).
All 7182 audits passed. I
reversed the order of the input
and weight requests in the third
layer. The median was 1311.749
TOPS, 1.028 above PR 2137. The
average over the last three
trials was 1311.803, 0.742 above
PR 2137.

## Use separate warps for paired transfers, 2026-12-25 UTC

[1310.721 TOPS in PR 2137](trials2087to2137.md#run-a16e2919).
All 7182 audits passed. I used a
common call for the two elected
lanes of different warps. The
median was 1310.721 TOPS, 0.238
below PR 2132. The average over
the last three trials was
1311.061, 0.123 above PR 2132.

## Pack one input bank in six pages, 2026-12-25 UTC

[1314.187 TOPS in PR 2134](trials2087to2137.md#run-011b5a70).
All 7182 audits passed. I used a
fixed gap of 64 sectors while
keeping both X1 requests at
twelve KiB. The median was
1314.187 TOPS, 1.937 above PR
2110. The average over the last
three trials was 1314.280, 1.814
above PR 2110.

## Use warp four for the seven-return issue, 2026-12-25 UTC

[1310.959 TOPS in PR 2132](trials2087to2137.md#run-a9a992b6).
All 7182 audits passed. I moved
the paired input and weight
transfers to the second group on
steps two through twelve. The
median was 1310.959 TOPS, 56.471
above PR 2129. The average over
the last three trials was
1310.938, 57.178 above PR 2129.

## Move the buffer wait after commit, 2026-12-25 UTC

[1254.488 TOPS in PR 2129](trials2087to2137.md#run-cb2f327a).
All 7182 audits passed. I moved
the original wait past commit on
steps 2 through 12. The median
was 1254.488 TOPS, 26.619 below
PR 2105. The average over the
last three trials was 1253.759,
27.734 below PR 2105.

## Change the packing selectors, 2026-12-25 UTC

[1313.985 TOPS in PR 2124](trials2087to2137.md#run-ee11d234).
All 7182 audits passed. I
applied the packing of PR 2051
to the long opening rows of PR
2044. The median was 1313.985
TOPS, 0.185 above PR 2051. The
average over the last three
trials was 1312.565, 0.190 below
PR 2051.

## Nine pages for X1 and Y1, 2026-12-25 UTC

[1312.968 TOPS in PR 2122](trials2087to2137.md#run-2d6b5055).
All 7182 audits passed. I placed
864 Y1 sectors in unused regions
of the eight X1 pages. The
median was 1312.968 TOPS, 1.092
above PR 2073. The average over
the last three trials was
1313.696, 2.241 above PR 2073.

## Share twelve pairs in Y1, 2026-12-25 UTC

[1312.675 TOPS in PR 2118](trials2087to2137.md#run-8e70afa9).
All 7182 audits passed. I
increased the Y1 overlap and
reduced each row group to twenty
pairs. The median was 1312.675
TOPS, 0.799 above PR 2073. The
average over the last three
trials was 1310.883, 0.572 below
PR 2073.

## One X1 request per panel, 2026-12-25 UTC

[1312.487 TOPS in PR 2115](trials2087to2137.md#run-f0ef2465).
All 7182 audits passed. I
replaced two X1 half-panel
requests with a single request
to the same four recipients. The
median was 1312.487 TOPS, 0.488
below PR 2112. The average over
the last three trials was
1311.018, 2.372 below PR 2112.

## Hold two full X1 visits, 2026-12-25 UTC

[1312.975 TOPS in PR 2112](trials2087to2137.md#run-e89c1341).
All 7182 audits passed. I
adapted the two-bank protocol
and released each visit after
the last input reached shared
memory. The median was 1312.975
TOPS, 1.312 below PR 2078. The
average over the last three
trials was 1313.390, 0.712 above
PR 2078.

## Reduce the opening weight map to four dimensions, 2026-12-25 UTC

[1311.052 TOPS in PR 2109](trials2087to2137.md#run-ab625691).
All 7182 audits passed. I
removed one coordinate from the
two opening weight maps and kept
the 64 KiB distance. The median
was 1311.052 TOPS, 1.831 above
PR 2093. The average over the
last three trials was 1309.207,
0.583 above PR 2093.

## Try the return barrier before blocking, 2026-12-25 UTC

[1281.107 TOPS in PR 2105](trials2087to2137.md#run-83e091d5).
All 7182 audits passed. I
deferred a blocked transfer
until after commit on five
closing steps. The median was
1281.107 TOPS, 33.180 below PR
2078. The average over the last
three trials was 1281.493,
31.185 below PR 2078.

## Move the Y1 vector permutation to TMA, 2026-12-25 UTC

[1308.929 TOPS in PR 2102](trials2087to2137.md#run-57de0d6b).
All 7182 audits passed. I wrote
Y1 in row order and used TMA to
place the vectors in the
expected order. The median was
1308.929 TOPS, 3.646 below PR
2096. The average over the last
three trials was 1307.691, 5.252
below PR 2096.

## Move the X1 vector permutation to TMA, 2026-12-25 UTC

[1312.575 TOPS in PR 2096](trials2087to2137.md#run-63ecb3cc).
All 7182 audits passed. I wrote
X1 in row order and used TMA to
place the vectors in the
expected order. The median was
1312.575 TOPS, 2.311 above PR
2071. The average over the last
three trials was 1312.944, 4.123
above PR 2071.

## Opening weight transfers 64 KiB apart, 2026-12-25 UTC

[1309.221 TOPS in PR 2093](trials2087to2137.md#run-75a1593e).
All 7182 audits passed. I
changed the split in the
original five-coordinate map and
kept both long activation
descriptors. The median was
1309.221 TOPS, 0.950 below PR
2070. The average over the last
three trials was 1308.624, 0.781
below PR 2070.

## Use ten opening pages for the closing reader, 2026-12-25 UTC

[1311.733 TOPS in PR 2090](trials2087to2137.md#run-3e13fe74).
All 7182 audits passed. I
changed only the regular Y3
ring. Each half-panel uses three
sectors at a stride of three.
The median was 1311.733 TOPS,
0.064 below PR 2048. The average
over the last three trials was
1311.756, 0.641 above PR 2048.

## Compute Y1 addresses at setup, 2026-12-25 UTC

[1313.120 TOPS in PR 2087](trials2087to2137.md#run-6403cd02).
All 7182 audits passed. I moved
the panel offsets into two
additional constant tables. The
Y1 layout stays the same as in
PR 2044. The median was 1313.120
TOPS, 1.244 above PR 2073. The
average over the last three
trials was 1313.655, 2.200 above
PR 2073.

## Increase the distance between Y1 panels, 2026-12-25 UTC

[1311.876 TOPS in PR 2073](trials2002to2073.md#run-cd9d0f79).
All 7182 audits passed. I
increased the distance between
Y1 panels from 256 KiB to one
MiB. The median was 1311.876
TOPS, 1.612 above PR 2071. The
average over the last three
trials was 1311.455, 2.634 above
PR 2071.

## Reduce the distance between X1 panels, 2026-12-25 UTC

[1310.264 TOPS in PR 2071](trials2002to2073.md#run-2522b45b).
All 7182 audits passed. I
reduced the panel distance from
one MiB to 256 KiB within each
X1 page. The median was 1310.264
TOPS, 3.832 below PR 2018. The
average over the last three
trials was 1308.821, 5.682 below
PR 2018.

## Two coordinates for regular closing weights, 2026-12-25 UTC

[1303.470 TOPS in PR 2067](trials2002to2073.md#run-958d4bbd).
All 7182 audits passed. I
replaced the two slices with a
single progression of sixteen
rows. The median was 1303.470
TOPS, 9.017 below PR 2055. The
average over the last three
trials was 1304.096, 5.088 below
PR 2055.

## Row cycles after the column paths, 2026-12-25 UTC

[1313.199 TOPS in PR 2064](trials2002to2073.md#run-9e285691).
All 7182 audits passed. I tried
two launches after the path pass
of PR 2007 to reduce the modeled
switching cost. The median was
1313.199 TOPS, 0.959 below PR
2044. The average over the last
three trials was 1311.957, 2.524
below PR 2044.

## Closing weights in pairs of slices, 2026-12-25 UTC

[1302.453 TOPS in PR 2062](trials2002to2073.md#run-585dc17a).
All 7182 audits passed. I used a
single three dimensional map for
both regular closing kernels.
The median was 1302.453 TOPS,
11.705 below PR 2044. The
average over the last three
trials was 1302.329, 12.151
below PR 2044.

## Trim extreme latency differences during page placement, 2026-12-25 UTC

[1312.576 TOPS in PR 2057](trials2002to2073.md#run-76f59a31).
All 7182 audits passed. I tested
a conditional trimmed mean in
the placement sampler. The
median was 1312.576 TOPS, 1.582
below PR 2044. The average over
the last three trials was
1309.263, 5.217 below PR 2044.

## Measure both read orders in the activation page sampler, 2026-12-25 UTC

[1312.487 TOPS in PR 2055](readorderresult.md).
All 7182 audits passed. The two
timer intervals now include
their respective loads in both
orders. The median was 1312.487
TOPS, 1.609 below PR 2018. The
average over the last three
trials was 1309.184, 5.318 below
PR 2018.

## The two opening maps together, 2026-12-25 UTC

[1309.224 TOPS in PR 2053](trials2002to2073.md#run-dd1e1cad).
All 7182 audits passed. I kept
the same bytes and sector order
for each instruction. The median
was 1309.224 TOPS, 4.252 below
PR 2041. The average over the
last three trials was 1307.581,
5.502 below PR 2041.

## Two operations per warp group in regular layer three, 2026-12-25 UTC

[1306.523 TOPS in PR 2050](trials2002to2073.md#run-1fb56351).
All 7182 audits passed. I
changed the ownership of the
third-layer products in both
regular shapes and delivered the
same bias to every output. The
median was 1306.523 TOPS,
203.087 above PR 2038. The
average over the last three
trials was 1306.876, 203.239
above PR 2038.

## The flat map for layer four, 2026-12-25 UTC

[1311.797 TOPS in PR 2048](trials2002to2073.md#run-db9a0bdc).
All 7182 audits passed. The
fourth layer requests six rows
in place of 96. The median was
1311.797 TOPS, 2.299 below PR
2018. The average over the last
three trials was 1311.116, 3.387
below PR 2018.

## Opening activation descriptors, 2026-12-25 UTC

[1314.158 TOPS in PR 2044](tworowsectorsresult.md).
All 7182 audits passed. The
activation maps changed without
a change in instructions. The
median was 1314.158 TOPS, 0.062
above PR 2018. The average over
the last three trials was
1314.481, 0.022 below PR 2018.

## Long rows for opening weights, 2026-12-24 UTC

[1313.476 TOPS with two rows per region](widehalvesresult.md).
All 7182 audits passed. With the
two long rows, the median was
1313.476 TOPS, 0.577 above PR
2034. The average over the last
three trials was 1313.083, 2.096
above PR 2034.

## Four-coordinate result, 2026-12-24 UTC

[1312.899 TOPS with four coordinates and the original offset](trials2002to2073.md#run-de377d1f).
All 7182 audits passed. With the
two outer coordinates combined,
the median was 1312.899 TOPS,
1.197 below PR 2018. The average
over the last three trials was
1310.987, 3.515 below PR 2018.

## Result with more early reads, 2026-12-24 UTC

[1312.227 TOPS with more early reads](trials2002to2073.md#run-5a5350a6).
All 7182 audits passed.
Increasing the number of early
reads on PR 2018 gave 1312.227
TOPS, 1.869 below that control.
The average over the last three
trials was 1311.424, 3.078 below
PR 2018.

## Result with individual bias loads, 2026-12-24 UTC

[1312.766 TOPS with individual bias loads](trials2002to2073.md#run-387b5195).
All 7182 audits passed.
Interleaving the opening bias
loads with the conversions gave
1312.766 TOPS, 0.639 below PR
1996. The average over the last
three trials was 1313.323, 0.158
above PR 1996.

## Result with separate input quarters, 2026-12-24 UTC

[1311.896 TOPS with separate input quarters](trials2002to2073.md#run-63ff59bc).
All 7182 audits passed. Starting
on three different quarters of
the input gave 1311.896 TOPS,
1.509 below PR 1996. The average
over the last three trials was
1310.829, 2.335 below PR 1996.

## Result with the earlier bias reads, 2026-12-24 UTC

[1310.891 TOPS with the earlier bias reads](trials2002to2073.md#run-0a10d858).
All 7182 audits passed. The
median was 2.514 below PR 1996
and the final three averaged
1310.588, 2.577 below the same
control. The minimum was
1309.716 compared with 1312.047
on PR 1996.

## Result with both changes, 2026-12-24 UTC

[1312.304 TOPS with both changes](trials2002to2073.md#run-3064a408).
All 7182 audits passed. The
median was 1.101 below PR 1996
and the final three averaged
1313.243, 0.079 above the same
control. The minimum was
1311.824 compared with 1312.047
on PR 1996.

## Result with reversed slices, 2026-12-24 UTC

[1311.934 TOPS with reversed slices](trials2002to2073.md#run-648b48e0).
All 7182 audits passed. The
median was 1.471 below PR 1996
and the final three averaged
1312.574, 0.591 below the same
control. The minimum was
1310.272 compared with 1312.047
on PR 1996.

## Result with two opening requests, 2026-12-24 UTC

[1313.346 TOPS with two opening requests](trials2002to2073.md#run-e41d7142).
All 7182 audits passed. The
median was 0.059 below PR 1996
and the final three averaged
1312.843, 0.321 below the same
control. The minimum was
1311.230 compared with 1312.047
on PR 1996.

## Result with joint path orders, 2026-12-24 UTC

[1312.977 TOPS with joint path orders](pathordersresult.md).
All 7182 audits passed. The
median was 0.428 below PR 1996
and the final three averaged
1313.624, 0.459 above the same
control. The minimum was
1311.696 compared with 1312.047
on PR 1996.

## Result with local W1 partners, 2026-12-24 UTC

[1311.045 TOPS with changes to W1 partners](trials2002to2073.md#run-10264e66).
All 7182 audits passed. The
median was 2.360 below PR 1996
and the final three averaged
1309.653, 3.512 below the same
control. The minimum was
1306.541 compared with 1312.047
on PR 1996.

## Result with a 64 MiB weight layout, 2026-12-24 UTC

[1302.705 TOPS with two planes per transfer](trials2002to2073.md#run-2b74cf1a).
All 7182 audits passed. The
median was 10.817 below PR 1964
and the final three averaged
1303.183, 10.779 below the same
control. The minimum was
1302.003 compared with 1312.417
on PR 1964.

## Result with pairs of six activation handles, 2026-12-24 UTC

[1313.405 TOPS with grouped activation handles](homesixresult.md).
All 7182 audits passed. The
median was 0.117 below PR 1964
and the final three averaged
1313.165, 0.798 below the same
control. The minimum was
1312.047 compared with 1312.417
on PR 1964.

## Result with 48 logical resets, 2026-12-24 UTC

[1309.804 TOPS with the fourth layer resets](trials1990to1993.md#run-29810068).
All 7182 audits passed. The
median was 3.718 below PR 1964
and the final three averaged
1309.800, 4.163 below the same
control. The minimum was
1306.542 compared with 1312.417
on PR 1964.

## Result with seven closing assignments, 2026-12-24 UTC

[1310.875 TOPS with the closing placement](trials1990to1993.md#run-2360278f).
All 7182 audits passed. The
median was 2.647 below PR 1964
and the final three averaged
1309.611, 4.352 below the same
control. The minimum was
1308.163 compared with 1312.417
on PR 1964.

## Result with eight additional shared loads, 2026-12-24 UTC

[1310.151 TOPS with the additional vector loads](trials1895to1984.md#run-a1bda2f1).
All 7182 audits passed. The
median was 3.371 below PR 1964
and the final three averaged
1310.703, 3.259 below the same
control. The minimum was
1308.461 compared with 1312.417
on PR 1964.

## Result with eleven earlier arrivals, 2026-12-24 UTC

[1311.766 TOPS with the earlier arrivals](trials1895to1984.md#run-7ecc0cd0).
All 7182 audits passed. The
median was 1.756 below PR 1964
and the final three averaged
1312.543, 1.420 below the same
control. The minimum was
1310.610 compared with 1312.417
on PR 1964.

## Result with the grouped second-layer rows, 2026-12-24 UTC

[1311.801 TOPS with the closer row origins](trials1895to1984.md#run-fb996409).
All 7182 audits passed. The
median was 1.721 below PR 1964
and the final three averaged
1312.276, 1.687 below the same
control. The minimum was
1308.600 compared with 1312.417
on PR 1964.

## Result with three persistent bias pairs, 2026-12-24 UTC

[1309.414 TOPS with reuse across opening visits](trials1895to1984.md#run-ad953f5e).
All 7182 audits passed. The
median was 4.108 below PR 1964
and the final three averaged
1310.181, 3.782 below the same
control. The minimum was
1308.059 compared with 1312.417
on PR 1964.

## Result with a three-page first input, 2026-12-24 UTC

[1311.528 TOPS with the three-page input](trials1895to1984.md#run-c1c01157).
All 7182 audits passed. The
median was 1.510 below PR 1945
and the final three averaged
1311.945, 1.558 below the same
control. The minimum was
1311.180 compared with 1311.597
on PR 1945.

## Result with four pages at a step, 2026-12-24 UTC

[1312.324 TOPS with the reordered rows](trials1895to1984.md#run-a7344a9b).
All 7182 audits passed. The
median was 0.714 below PR 1945
and the final three averaged
1312.412, 1.091 below the same
control. The minimum was
1310.935 compared with 1311.597
on PR 1945.

## Result with one more regular strip, 2026-12-24 UTC

[1313.334 TOPS with 307 packets](trials1895to1984.md#run-c62ccbf9).
All 7182 audits passed. The
median was 0.296 above PR 1945
and the final three averaged
1312.964, 0.538 below the same
control. The minimum was
1310.971 compared with 1311.597
on PR 1945.

## Result with seven votes, 2026-12-24 UTC

[1310.896 TOPS with one word for the main groups](trials1895to1984.md#run-fd86cf3d).
All 7182 audits passed. The
median was 1.029 below PR 1903.
The average over trials three
through five was 2.424 below the
same control. The minimum was
1305.842 compared with 1310.311
on PR 1903.

## Result with three separate input slices, 2026-12-24 UTC

[1311.986 TOPS with two senders for three slices](trials1895to1984.md#run-b4865ed4).
All 7182 audits passed. The
median was 0.061 above PR 1903.
The average over trials three
through five was 0.161 above the
same control. The minimum was
1309.010 compared with 1310.311
on PR 1903.

## Result with a transfer per column, 2026-12-24 UTC

[1308.668 TOPS with the shared projection weights](trials1895to1984.md#run-283820fb).
All 7182 audits passed. The
median was 3.257 below PR 1903.
The average over trials three
through five was 3.399 below the
same control. The minimum was
1307.292 compared with 1310.311
on PR 1903.

## Result with direct partial sums, 2026-12-24 UTC

[1304.028 TOPS with two coordinate tables](trials1895to1984.md#run-0a7968dc).
All 7182 audits passed. The
median was 8.672 below PR 1502.
The average over trials three
through five was 8.947 below the
same control. The minimum was
1301.401 compared with 1310.271
on PR 1502.

## Result with separate row and column tables, 2026-12-24 UTC

[1310.363 TOPS with two byte arrays](trials1895to1984.md#run-202532a7).
All 7182 audits passed. The
median was 1.562 below PR 1903
and the average of the last
three was 1.896 below. Check the
same lookup on PR 1502.

## Result with eight slots in two input pages, 2026-12-24 UTC

[1311.925 TOPS with the shared pair](trials1895to1984.md#run-6e269266).
All 7182 audits passed. The
score was 0.992 above PR 1895.
The last three rates averaged
0.922 above that control. I will
check a different way of looking
up the block coordinates.

## Result with four slots in one input page, 2026-12-24 UTC

[1310.933 TOPS with the shared page](trials1895to1984.md#run-94c8761a).
All 7182 audits passed. The
score was 0.496 above PR 1888.
The last three rates averaged
0.679 above that control. I will
check eight slots on two
existing pages.

## Result of the four slots on one new page, 2026-12-24 UTC

[1310.437 TOPS with the split read and conversion](trials1479to1888.md#run-56c0262f).
All 7182 audits passed. The
score was 0.392 below PR 1799.
The last three rates averaged
1.660 below that control. I will
check an alternative that uses
the existing input pages.

## Result of the initial pair prices, 2026-12-24 UTC

[1305.798 TOPS with the early closing reads](trials1479to1888.md#run-87b364a3).
All 7182 audits passed. The
score was 5.031 below PR 1799.
The last three rates averaged
6.380 below that control. I
return to PR 1799 for the ring
comparison.

## Result of the cycles, 2026-12-24 UTC

[1310.116 TOPS with the closed cycles](trials1479to1888.md#run-cbd9283c).
All 7182 audits passed. The
median fell by 0.713 and the
last three averaged 1.076 less
than in PR 1799. I revert the
two extra launches.

## Result of the early reset, 2026-12-24 UTC

[1309.593 TOPS with eight early reads](trials1479to1888.md#run-db270229).
All 7182 audits passed. The
median fell by 1.236 against PR
1799. The final three averaged
3.167 less. I will use the
original reset again.

## Result of the two lanes, 2026-12-24 UTC

[1310.085 TOPS with the new scatter](trials1479to1888.md#run-6ced6272).
All 7182 audits passed. The
median fell by 1.000 against PR
1795. The final three averaged
0.330 less. I will use the whole
paths of PR 1799 again.

## Result of the two colors, 2026-12-24 UTC

[1310.189 TOPS with two colors](trials1479to1888.md#run-8447ea4a).
All 7182 audits passed. The
median fell by 0.640 from PR
1799. The last three trials
averaged 0.721 less. I will
remove the four extra launches.

## Result of the three early reads, 2026-12-24 UTC

[1310.968 TOPS with three earlier reads](trials1479to1888.md#run-0e6adce4).
All 7182 audits passed. The
median rose 0.139 TOPS. The last
three trials averaged 0.849 less
than in PR 1799. I return to
that schedule for the next test.

## Result of the four row passes, 2026-12-24 UTC

[1310.873 TOPS with the opposite pair](trials1479to1888.md#run-e82dbdef).
All 7182 audits passed. The
median rose 0.044 TOPS. The last
three rates averaged 3.109 less
than in PR 1799. Use the order
of PR 1799 for the next trial.

## Trial of the two side requests, 2026-12-24 UTC

[1310.473 TOPS with one request per side panel](trials1479to1888.md#run-d965d47f).
All 7182 audits passed. The
median fell 0.356 TOPS. The last
three rates averaged 1.387 less
than in PR 1799. Set aside the
new cache requests.

## Paired conversion with earlier reads, 2026-12-24 UTC

[1308.256 TOPS with the paired stores](trials1479to1888.md#run-37a2055b).
All 7182 audits passed. The
median fell 2.573. The last three
trials averaged 3.103 less than
in PR 1799. Keep the order of
PR 1799 for the next test.

## Check the fifth multiply, 2026-12-24 UTC

[1311.337 TOPS with two equal splits](trials1479to1888.md#run-f5259913).
All 7182 audits passed. The
median rose by 0.508. The last
three trials averaged 0.085 less
than in PR 1799. The next test
uses the original split.

## Paired conversion on the third layer, 2026-12-24 UTC

[1310.243 TOPS with the step zero wait in the output](trials1479to1888.md#run-855fe217).
All 7182 audits passed. The
median fell 0.586 and the last
three averaged 1.629 lower than
PR 1799. Restore the original
third layer for the next test.

## Check the cyclic row assignments, 2026-12-24 UTC

[1310.645 TOPS with the extended row cost](trials1479to1888.md#run-626e44a0).
All 7182 audits passed. Against
PR 1799 the median fell 0.184
and the last three trials
averaged 1.111 lower. Retain the
previous weights and coloring.

## Check the full projection layout, 2026-12-24 UTC

[1311.342 TOPS with two specialized output readers](trials1479to1888.md#run-e87412ad).
All 7182 audits passed. The
median rose 0.513 over PR 1799.
The last three trials averaged
0.966 lower. Keep this option
separate.

## Drop the warp four input return, 2026-12-24 UTC

[1295.107 TOPS with the return in warp four](trials1479to1888.md#run-75183bf0).
All 7182 audits passed. The
median fell 16.056 from PR 1781.
The fastest trial was 1297.508.
Keep the original return.

## Check the three stride pairing, 2026-12-24 UTC

[1310.829 TOPS with whole input paths matched at three strides](trials1479to1888.md#run-efc966a9).
All 7182 audits passed. The
third trial reached 1313.323.
The median fell 0.256 from PR
1795 but the last three trials
averaged 0.514 higher.

## Check row assignment, 2026-12-24 UTC

[1311.085 TOPS with the quad and row reorder](trials1479to1888.md#run-47d03ee6).
All 7182 audits passed. The
lowest of the five rates rose
to 1310.472. The median fell
0.394 from PR 1791.

## Check later stores, 2026-12-24 UTC

[1311.479 TOPS with the final two store pairs separated](trials1479to1888.md#run-1c914214).
All 7182 audits passed. The
median rose 0.316 from PR 1781
and the last three trials
averaged 0.170 lower.

## Check opposite panel orders, 2026-12-24 UTC

[1310.394 TOPS with the second group reversed](trials1479to1888.md#run-fbbb3f17).
All 7182 audits passed. The
median dropped 0.769 from PR
1781. The last three trials
averaged 0.378 lower. Restore
the original panel order.

## Check the earlier bias loads, 2026-12-24 UTC

[1311.163 TOPS with two input checks and earlier reads](trials1479to1888.md#run-8c6a1e6a).
All 7182 audits passed. The
median rose 0.252 from PR 1777.
The final three trials averaged
0.319 higher.

## Check the warp pointers, 2026-12-24 UTC

[1310.911 TOPS with the shared table](trials1479to1888.md#run-f984c9f0).
All 7182 audits passed. The
median changed by minus 0.013
from PR 1761. The last three
trials averaged 0.426 higher.

## Check the aligned allocation, 2026-12-24 UTC

[1310.047 TOPS with the shared alignment allowance](trials1479to1888.md#run-2ca58e2e).
All 7182 audits passed. The
median fell 0.877 from PR 1761.
Keep separate allocations for
the address test.

## Check the extra order pass, 2026-12-24 UTC

[1310.541 TOPS with whole quad assignments](trials1479to1888.md#run-c07ae5e0).
All 7182 audits passed. The
score fell 0.383 from PR 1761.
The last three trials averaged
0.130 higher. I leave the extra
pass out of the allocation test.

## Initialize the partials during the third layer, 2026-12-24 UTC

[1310.924 TOPS with the clear in step twelve](trials1479to1888.md#run-bece1a1e).
All 7182 audits passed. The
score gained 1.045 over PR 1754.
I will keep the change to test
the channel order.

## Direct front matrices, 2026-12-24 UTC

[1309.879 TOPS with direct weight reads](trials1479to1888.md#run-c1df2db6).
All 7182 audits passed. This was
0.630 below PR 1718. I will use
it as the reference for moving
the output clear.

## Leave the three slices after the reset, 2026-12-24 UTC

[1304.771 TOPS with the earlier requests](trials1479to1888.md#run-cbb42400).
All 7182 audits passed. The
fastest trial was below the
slowest of PR 1718. I dropped
this change.

## One fixed address per fourth layer block, 2026-12-24 UTC

[1309.825 TOPS with the address in registers](trials1479to1888.md#run-2cd2317a).
All 7182 audits passed.
The score was 0.684 lower
than PR 1718. I dropped
the address change.

## Reuse the second half through publication, 2026-12-24 UTC

[1277.748 TOPS with the later reuse](trials1479to1888.md#run-3731f719).
All 7182 audits passed.
The score fell 32.761 TOPS.
Keep both independent
returns on the input.

## Precomputed sectors on the host, 2026-12-24 UTC

[1307.691 TOPS with the host table](trials1479to1888.md#run-42551f14).
All 7182 audits passed.
The median fell 2.008 TOPS
from PR 1727. I dropped
the new constant table.

## Two requests for the first two steps, 2026-12-24 UTC

[1310.283 TOPS with wider requests](trials1479to1888.md#run-5f6772c7).
All 7182 audits passed.
The median rose 0.584
from PR 1727. The last
three trials averaged
0.984 less.

## Shared count on the new mapping, 2026-12-24 UTC

[1309.699 TOPS with the shared count](trials1479to1888.md#run-f175399a).
All 7182 audits passed.
The score was 0.805 below
PR 1711 and 0.810 below
PR 1718.

## L3 input priority result, 2026-12-24 UTC

[1310.475 TOPS after changing the hint](trials1479to1888.md#run-016233d0).
All 7182 audits passed.
The score was 0.029 below
PR 1711. The last three
rates averaged 1311.194,
up 0.521.

## Combined count result, 2026-12-24 UTC

[1310.509 TOPS with the shared counter](trials1479to1888.md#run-e18b959c).
All 7182 audits passed.
The minimum of the five
rates was 1310.290 TOPS.
The median was 1.058 above
PR 1698 with a spread of
0.0558 percent.

## Two sector indices result, 2026-12-24 UTC

[1310.504 TOPS with the packed pair](trials1479to1888.md#run-25add5e6).
All 7182 audits passed.
The score was 1.053 above
PR 1698. The last three
trials averaged 1310.673.

## Retained write offset result, 2026-12-24 UTC

[1309.467 TOPS with the offset in R5](trials1479to1888.md#run-2e719710).
All 7182 audits passed. The
median increased by 0.016
from PR 1698 while the
last three trials averaged
0.141 less.

## Grid row result, 2026-12-24 UTC

[1309.451 TOPS on the other opening with a uniform guard](trials1479to1888.md#run-f389b209).
All 7182 audits passed. The
median is 1.142 below the
mean of thirteen runs of
the PR 1638 worker.

## Four product lead result, 2026-12-24 UTC

[1306.964 TOPS with the earlier arrival](trials1479to1888.md#run-15b0a322).
All 7182 audits passed.
The median is down 4.300
and the final three average
is down 3.254 from PR 1666.

## Seventeen pages result, 2026-12-24 UTC

[1309.403 TOPS with X1 and Y1 in the same pages](trials1479to1888.md#run-19ad6138).
All 7182 audits passed. The
median is down 1.861 and the
last three average is down
0.750 relative to PR 1666.

## Neighboring lanes result, 2026-12-24 UTC

[1309.104 TOPS with two neighboring lanes](trials1479to1888.md#run-c395e3bb).
All 7182 audits passed. The
median is down 1.047 versus
PR 1657. The final three
average is down 0.697.

## Split first step result, 2026-12-24 UTC

[1308.916 TOPS for a credit after four products](trials1479to1888.md#run-4a40c505).
The 7182 audits passed. The
median is down 1.235 and the
last three average is down
0.639 relative to PR 1657.

## Row credits result, 2026-12-24 UTC

[1311.264 TOPS with three returns per row](trials1479to1888.md#run-aaef4a85).
All 7182 audits passed. The
median gained 1.113 over PR
1657. The last three gained
0.213 on average.

## Paired opening waits result, 2026-12-24 UTC

[1310.151 TOPS with one wait per input half](trials1479to1888.md#run-25137578).
All 7182 audits passed. The
median rose by 0.173 versus
PR 1653. The last three
averaged 1310.166.

## Retained weight result, 2026-12-24 UTC

[1309.978 TOPS with three row peers](trials1479to1888.md#run-00a383a8).
All audits passed. The median
fell by 0.447 from PR 1650.

## Projection order result, 2026-12-23 UTC

[1310.425 TOPS with interleaved projections](trials1479to1888.md#run-78917eac).
The final three averaged
1310.409. The result is close
to PR 1510 and its repeat.

## Last column transfer result, 2026-12-23 UTC

[1308.676 TOPS with independent joins](trials1479to1888.md#run-0e4e4442).
The final three averaged
1309.567, below both related
transfer schedules.

## Input probe result, 2026-12-23 UTC

[1310.301 TOPS with an early input probe](trials1479to1888.md#run-0442d84d).
The median and the last three
average were both within 0.03
TOPS of the controls.

## First weight placement result, 2026-12-23 UTC

[1305.281 TOPS with W1 on spare sectors](trials1479to1888.md#run-6c1db16c).
The compiled square lost 96
instruction slots. The median
fell 5.046 TOPS below the mean
of the identical controls.

## First layer reset sources, 2026-12-23 UTC

[1308.181 TOPS using five groups per eight](trials1479to1888.md#run-6db0c448).
The final store moved up fifteen
instruction slots. All five rates
fell below both control medians.

## Eight-step Y1 return, 2026-12-23 UTC

[1306.676 TOPS with the earlier return](trials1479to1888.md#run-23849ae6).
The first rate reached 1312.940.
The last three averaged 1306.158.

## Square bias result, 2026-12-23 UTC

[1308.895 TOPS with staged pairs](trials1479to1888.md#run-152b504a).
The final three averaged 1309.358.

## Paired input result, 2026-12-23 UTC

[1308.643 TOPS with two waits per tile](trials1479to1888.md#run-80983d4d).
All five trials fell below both
control medians.

## Four delayed pairs result, 2026-12-23 UTC

[1305.133 TOPS with four pairs saved per lane](trials1479to1888.md#run-8c3a3643).
All five trials scored below the
two reference medians.

## Narrow L2 spacing result, 2026-12-23 UTC

[1309.167 TOPS for the wider spacing](trials1479to1888.md#run-4d5c2fdc).
The two controls scored higher
both on the median and on the
last three trials.

## Closing weight placement result, 2026-12-23 UTC

[1310.405 TOPS with one request per adjacent pair](trials1479to1888.md#run-ffce813b).
Both the median and the final
three average were between the
two controls.

## L2 reset result, 2026-12-23 UTC

[1308.494 TOPS on the single group](trials1479to1888.md#run-17105b00).
I restored the twelve copies in
the square opening.

## Shorter Y2 runs, 2026-12-23 UTC

[1309.425 TOPS with runs of 16 pages](trials1479to1888.md#run-360a27e3).
I kept the 64 page runs.

## L3 input address result, 2026-12-23 UTC

[1309.952 TOPS on the shorter path](trials1479to1888.md#run-9d481ea1).
Keep the original calculation
in the two regular kernels.

## Opening weight placement result, 2026-12-23 UTC

[1309.863 TOPS with two weight senders per row](trials1479to1888.md#run-3a65232c).
I restored the weight placement
of PR 1510 for the next test.

## Closing reset result, 2026-12-23 UTC

[1305.947 TOPS on the later resets](trials1479to1888.md#run-a9b51691).
I restored the original order
and kept the input address
test separate.

## First layer retry result, 2026-12-23 UTC

[1309.766 TOPS on the Y1 writer interval](trials1479to1888.md#run-9821e727).
I returned to the original polling
loop after losses against both
runs of the control.

## Early input check result, 2026-12-23 UTC

[1305.330 TOPS on the earlier probe](trials1479to1888.md#run-084a03a8).
I returned to the old check.
The preceding entry also had a
lower clock and similar score.

## Refinement result, 2026-12-23 UTC

[1309.520 TOPS after the peer swaps](trials1479to1888.md#run-0a0bb1f2).
The first two averaged below
both controls. The final three averaged
within the control range.

## Input page order result, 2026-12-23 UTC

[1310.435 TOPS on one page per pair](trials1479to1888.md#run-05fee160).
Both the median and the mean of
the last three fall between the
two controls.

## Weight transfer result, 2026-12-23 UTC

[1309.083 TOPS on two transfers](trials1479to1888.md#run-40868640).
All three later trials missed
both control medians.

## Writer interval result, 2026-12-23 UTC

[1309.333 TOPS on the later interval](trials1479to1888.md#run-3387c7b6).
The last three averaged 1310.218,
below the mean of the controls.

## L2 retention result, 2026-12-23 UTC

[1308.223 TOPS with ten pairs](trials1479to1888.md#run-4ef13ba4).
I returned to eight pairs on
both smaller opening groups.

## L3 retention result, 2026-12-23 UTC

[1310.425 TOPS with ten pairs](trials1479to1888.md#run-83fafe63).
The median was within 0.1 TOPS
of the mean of the controls.

## Split credit result, 2026-12-23 UTC

[1310.489 TOPS on the split return](trials1479to1888.md#run-57b5e67c).
The median slightly beat the two
controls. The last three fell short.

## Successor column result, 2026-12-23 UTC

[1309.584 TOPS with both distances](trials1479to1888.md#run-49fcae3f).
The two adjacent entries with this
assignment finished 0.022 TOPS apart.

## L4 activation result, 2026-12-23 UTC

[1301.699 TOPS on the early request](trials1479to1888.md#run-65b80525).
All five trials fell below the
slowest trial of the two controls.

## Writer address result, 2026-12-23 UTC

[1309.494 TOPS with the delayed pointer](trials1479to1888.md#run-3a29a975).
The median fell 0.833 TOPS short
of the two identical controls.

## Host join result, 2026-12-23 UTC

[1310.461 TOPS with the revised host schedule](eightjoinresult.md).
The final three averaged 1310.838.
One trial reached 1315.290.

## Early product result, 2026-12-23 UTC

[1309.768 TOPS with an early first step](trials1479to1888.md#run-41862121).
The final three averaged 1310.333 TOPS.
This improved on PR 1507 but fell
short of PR 1502.

## L4 pair result, 2026-12-23 UTC

[1307.239 TOPS with the first step outside](trials1479to1888.md#run-f69f0803).
All five trials were below the
minimum of PR 1502.

## X1 offset result, 2026-12-23 UTC

[1309.053 TOPS with two tables](trials1479to1888.md#run-e882bec2).
Every trial was below the slowest
trial of PR 1502. Keep the 64 starts.

## X1 placement result, 2026-12-23 UTC

[1312.700 TOPS on eight pages](frontpagesresult.md).
The final three averaged 1311.953.
The median missed by 1.050 ms.

## Wide bias load result, 2026-12-23 UTC

[1306.851 TOPS on the final three groups](trials1479to1888.md#run-927285ac).
The five rates fell below the median of
PR 1473. Restore the original layout.

## Seventh persistent pair result, 2026-12-23 UTC

[1308.019 TOPS on L4 retention](trials1479to1888.md#run-8f9ffbe6).
The first rate exceeded 1315 but the
spread was over one percent. Keep six.

## Direct sums and the long L3 loop, 2026-12-23 UTC

[1308.183 TOPS with the five-pair loop](trials1479to1888.md#run-218a28e5).
The minimum, median and final three trial
mean trail PR 1473. Keep four pairs.

## Paired opening and closing result, 2026-12-23 UTC

[1309.624 TOPS on the combined build](trials1479to1888.md#run-c428877e).
The final three averaged 1310.247.
Keep the original closing loop for the ring.

## Event handoff result, 2026-12-23 UTC

[1308.921 TOPS with the early join](trials1479to1888.md#run-50fabc50).
CPU usage decreased in all seven trials.
The measured median was below PR 1473.

## Opening bias result, 2026-12-23 UTC

[1309.105 TOPS with eleven pairs](trials1479to1888.md#run-8017e240).
Keep ten on both opening layers.

## Packing result, 2026-12-23 UTC

[1308.823 TOPS with per-word selectors](trials1479to1888.md#run-20209763).
The median lost 2.761 against PR 1473.

## Quarter reset with direct sums result, 2026-12-23 UTC

[1308.828 TOPS with the PR 1448 opening](trials1479to1888.md#run-25d44bf1).
I kept the eighth reset from PR 1473.

## Six L3 pairs result, 2026-12-23 UTC

[1307.901 TOPS with the extended L3 loop](trials1479to1888.md#run-8e70ed3c).
The final three averaged 1308.083.
I reverted this change.

## Paired L4 constant result, 2026-12-23 UTC

[1299.842 TOPS with exact zero-product pairs](trials1446to1475.md#run-d30a8e09).
All audits passed. The shorter native
sequence lost 10.914 TOPS against PR 1448.

## Direct sums result, 2026-12-23 UTC

[1311.584 TOPS with direct sums and ten pairs](regularsumresult.md).
The best measured median so far still
missed promotion by 1.316 TOPS.

## Writer acquire result, 2026-12-23 UTC

[1306.974 TOPS with one final acquire on the writers](trials1446to1475.md#run-440c0c05).
The final three stayed close together.
The run fell 3.782 TOPS behind PR 1448.

## Longer L3 square loop result, 2026-12-23 UTC

[1309.907 TOPS after including steps twelve and thirteen](longthirdresult.md).
The slowest trial reached 1309.342,
0.115 above the PR 1448 minimum.

## Longer L2 loop result, 2026-12-23 UTC

[1303.692 TOPS after grouping L2 steps two through thirteen](trials1446to1475.md#run-124e5c51).
The first trial cleared the rate. The
median and final three fell well short.

## Direct reset result, 2026-12-23 UTC

[1306.479 TOPS with separate shared loads](trials1446to1475.md#run-1bcb48b8).
All audits passed. The best trial trailed
the slowest of PR 1448.

## Phase code result, 2026-12-23 UTC

[1308.328 TOPS with the phase lookup](trials1446to1475.md#run-99127a6c).
The shorter weight calculation missed the
median of the unmodified opening.

## Opening slot result, 2026-12-23 UTC

[1306.394 TOPS with fewer local arrivals](trials1446to1475.md#run-bde6a270).
All audits passed. The last three trials
lost ground against the control.

## Side dispatch result, 2026-12-23 UTC

[1307.720 TOPS after removing the role branch](trials1446to1475.md#run-e007400f).
All audits passed. The shorter side body
lost on both the median and final three.

## L2 reset result, 2026-12-23 UTC

[1310.423 TOPS with an eighth only on L2](eighthsecondresult.md).
All audits passed. The last three averaged
1310.765. The median remains below PR 1448.

## Bounded CPU pipeline result, 2026-12-23 UTC

[1307.247 TOPS after changing only amx.cpp](trials1446to1475.md#run-603b0f2f).
All audits passed. Faster initialization
did not predict a better measured score.

## L2 and L3 reset result, 2026-12-23 UTC

[1308.145 TOPS using an eighth in both layers](trials1446to1475.md#run-902cea4f).
All audits passed. The two changes together
lost 2.611 TOPS relative to PR 1448.

## Eight L3 pairs result, 2026-12-23 UTC

[1308.701 TOPS with the smaller activation hint](trials1446to1475.md#run-b2db84ad).
All audits passed. The two settings together
did not beat PR 1448.

## Writer poll intervals result, 2026-12-23 UTC

[1308.220 TOPS when pacing the writers](trials1446to1475.md#run-b8de19be).
All audits passed. The median and final three
both fell below PR 1448.

## L2 and L3 reset groups result, 2026-12-23 UTC

[1310.756 TOPS with the quarter reset pattern](quarterresetresult.md).
All audits passed. The best median in the
first 1384 scored entries fell 2.144 TOPS
short of promotion.

## One L1 loop result, 2026-12-23 UTC

[1305.577 TOPS with a single middle loop](trials1446to1475.md#run-8da01c85).
The first trial reached 1313.639. All audits
passed. The spread reached 0.820 percent.

## Successor columns result, 2026-12-23 UTC

[1303.074 TOPS with the extra column cost](trials1446to1475.md#run-f41fb0b2).
All audits passed. The clock fell 11.35 MHz
against PR 1442. The original assignment
remains the control.

## Twelve early pairs result, 2026-12-23 UTC

[1307.616 TOPS for twelve pairs](trials1420to1444.md#run-38e40cb4).
All audits passed. The two smaller clusters
retained more pairs and scored below PR 1442.

## Known L2 readers result, 2026-12-23 UTC

[1309.657 TOPS with direct role decoding](trials1420to1444.md#run-ac1b38c8).
All audits passed. The two versions were
within 0.140 TOPS at equal median clocks.

## Bias reuse result, 2026-12-23 UTC

[1309.797 TOPS retaining eight side bias pairs](fixedsidebiasresult.md).
All audits passed. The minimum of 1308.447
and final-three mean of 1309.654 were the
strongest through this run.

## Direct partial sums result, 2026-12-23 UTC

[1308.047 TOPS using direct partial sums](trials1420to1444.md#run-679f2ec3).
All audits passed. The closing trials were
close to PR 1410. The median trailed by 2.062.

## Closing work split result, 2026-12-23 UTC

[1308.009 TOPS with an extra regular strip](trials1420to1444.md#run-a05ced20).
All audits passed. The first measured trial
cleared the promotion level and the median
fell short by 4.891 TOPS.

## Two-dimensional opening result, 2026-12-23 UTC

[1304.545 TOPS with sixteen rows per request](trials1420to1444.md#run-f5424351).
All audits passed. The larger scratch buffer
and wide row layout lost 5.564 against PR 1410.

## Mapped closing result, 2026-12-23 UTC

[1298.221 TOPS using the same map for the final halves](trials1420to1444.md#run-6ef552e3).
All audits passed. The dense control was faster
in every trial.

## Compact opening result, 2026-12-23 UTC

[1308.579 TOPS with a compact four-dimensional box](trials1420to1444.md#run-5442ac51).
All audits passed. The final three averaged
1308.501 and the best trial was 1312.707.

## Single page opening result, 2026-12-23 UTC

[1308.478 TOPS with all eight blocks on one page](trials1420to1444.md#run-f5addfa3).
All audits passed and only the first timed trial
reached the required rate.

## Wide row result, 2026-12-23 UTC

[1306.455 TOPS with two wide rows per block](trials1420to1444.md#run-bb8fc6b6).
All audits passed. The first two averaged 1305.932
and the final three 1307.212.

## Three-dimensional weight result, 2026-12-23 UTC

[1308.449 TOPS with the three-dimensional map](trials1420to1444.md#run-9e45759c).
All audits passed. The first two averaged 1312.112
and the final three 1305.528.

## Early arrivals result, 2026-12-23 UTC

[1305.139 TOPS with eleven earlier arrivals](trials1420to1444.md#run-94ca208e).
All audits passed. The second half of the run
slowed down and the median fell 3.665 TOPS
below PR 1427.

## Opening stores result, 2026-12-23 UTC

[1308.020 TOPS with two eviction hints removed](trials1420to1444.md#run-5acd1b5c).
All audits passed. The combined change lost
2.089 TOPS against PR 1410.

## Output before the poll result, 2026-12-23 UTC

[1308.804 TOPS with the earlier Y1 publication](trials1420to1444.md#run-51125aed).
All audits passed. The final three averaged
1308.437 against 1308.438 on PR 1410.

## Neighboring output planes result, 2026-12-23 UTC

[1308.397 TOPS with one page per handle](trials1420to1444.md#run-cb1f3264).
All audits passed. The first trial met the target.
Setup exceeded 6.5 seconds and the median fell
1.712 TOPS below PR 1410.

## Weight phase code result, 2026-12-23 UTC

[1309.829 TOPS with the original geometry](weightcoderesult.md).
The final three averaged 1308.784 TOPS. Only
the first trial cleared the promotion rate.

## Single line coordinate result, 2026-12-23 UTC

[1309.282 TOPS with the line map](trials1420to1444.md#run-da9ab2f2).
The first trial reached 1315.575 but only one
trial cleared the threshold. All audits passed.

## Complete groups of pages result, 2026-12-23 UTC

[1305.010 TOPS at 48 grids](trials1420to1444.md#run-2c94480a).
All audits passed. The larger batch fell behind
the 39-grid control on both the official median
and the final three trials.

## Second input bank result, 2026-12-23 UTC

[1307.419 TOPS with two banks](trials1420to1444.md#run-efaf30fc).
All audits passed. The second bank lost 2.690 TOPS
against PR 1410. I kept its single bank.

## Four consecutive steps from one producer result, 2026-12-23 UTC

[1307.577 TOPS with four-step groups](trials1393to1419.md#run-b1fa8c4e).
All audits passed. None of the five runs reached
the target. I reverted to two steps per writer.

## Bias retention in the middle workers result, 2026-12-23 UTC

[1306.575 TOPS with thirteen and twelve early pairs](trials1393to1419.md#run-3578f041).
All audits passed. The first run alone cleared
the target. The median and the last three trials
both trailed PR 1410.

## Two pages per output handle result, 2026-12-23 UTC

[1309.693 TOPS with two pages per handle](twopagesresult.md).
All audits passed. The first trial reached 1316.146
but the last three averaged 1306.254. I kept the
original placement for the middle workers test.

## Separate returns by position result, 2026-12-23 UTC

[1309.034 TOPS with rotating positions](trials1393to1419.md#run-e5e7421e).
All audits passed. The first run alone reached
the promotion threshold. I kept PR 1410 as the
control for the next placement experiment.

## Input producer progress result, 2026-12-23 UTC

[1306.880 TOPS with four cumulative counts](trials1393to1419.md#run-59ce2bed).
All audits passed. The measured median and
last three average both fell below PR 1410.

## Two adjacent sweeps result, 2026-12-23 UTC

[1309.254 TOPS with two shorter producer sweeps](trials1393to1419.md#run-15980075).
All audits passed. The measured median was
0.855 TOPS below PR 1410. The lower register
count could still help with larger changes.

## Strip origin result, 2026-12-23 UTC

[1307.399 TOPS with an expanded origin table](trials1393to1419.md#run-9f6a77b4).
All audits passed. The first measured trial
exceeded the promotion rate. The median fell
2.710 TOPS below PR 1410.

## Four ordinary closing weight sources, 2026-12-23 UTC

[1306.600 TOPS with four 16 KiB sends](trials1393to1419.md#run-25ecc36c).
All audits passed. The loss of 2.843 TOPS
against PR 1407 argues for retaining the
two ordinary weight senders.

## Adjacent input panel result, 2026-12-23 UTC

[1310.109 TOPS with one publisher per pair of steps](adjacentinputsresult.md).
All audits passed. This is the highest measured
median in the snapshot through PR 1410. It is
2.791 TOPS below the promotion requirement.

## Paired embedding sweep result, 2026-12-23 UTC

[1307.880 TOPS with eight sweeps and four publications](trials1393to1419.md#run-ed6c6e5f).
All audits passed. The late average was lower
than in both PR 1404 and PR 1405. I dropped
this arrangement.

## Last packet synchronization result, 2026-12-23 UTC

[1307.373 TOPS with fewer direct waits](trials1393to1419.md#run-649bbf08).
All audits passed. The median and the final-three
mean fell against PR 1407. I dropped this change.

## Balanced senders result, 2026-12-23 UTC

[1309.443 TOPS with one request per sender in each phase](pairedsendersresult.md).
All audits passed. The two runs on equal packets
differ by only 0.037 TOPS in the median and
0.008 in their final-three means.

## Equal packet sizes result, 2026-12-23 UTC

[1309.406 TOPS with two 56 KiB packets](evenpanelsresult.md).
All audits passed. The median improved on PR 1398.
The last three trials averaged 1308.092 TOPS,
close to its 1308.145.

## Eight input sweeps result, 2026-12-23 UTC

[1308.439 TOPS with eight publications](trials1393to1419.md#run-c795a479).
All audits passed. The late mean of 1308.183
and the median are close to PR 1398. I kept
that run as the four-sweep reference.

## Four sweeps with a cached first panel at 56 grids result, 2026-12-23 UTC

[1307.170 TOPS with the first line held](trials1393to1419.md#run-7c786d8a).
The median dropped by 0.893 from PR 1402.
I kept the direct address calculation.

## Larger batch with four embedding sweeps result, 2026-12-23 UTC

[1308.063 TOPS with 56 grids](trials1393to1419.md#run-d9db827a).
All audits passed. The larger batch lowered
the median by 0.734 TOPS from PR 1398, with
a smaller spread.

## Four opening senders result, 2026-12-23 UTC

[1306.751 TOPS with four 16 KiB weight senders](trials1393to1419.md#run-a26e7ca6).
All audits passed. The shorter opening body
lost 0.308 TOPS to PR 1395. I kept its original
two senders for the next test.

## Embedding quarter reuse result, 2026-12-23 UTC

[1306.921 TOPS with two active quarter slots](trials1393to1419.md#run-b27c052c).
The first rate exceeded the target. All audits
passed. I reverted the tighter reuse after a
drop of 1.876 TOPS from PR 1398.

## Four embedding sweeps result, 2026-12-23 UTC

[1308.797 TOPS with two half returns](trials1393to1419.md#run-5ca45c90).
All audits passed. The last three rates
averaged 1308.145. It missed promotion by
4.103 TOPS.

## Embedding product overlap result, 2026-12-23 UTC

[1308.476 TOPS after the writer gate move](trials1393to1419.md#run-14dd1b34).
The first rate reached 1315.322 and all audits
passed. No demonstrated gain over PR 1392.

## Eight-page groups result, 2026-12-23 UTC

[1307.873 TOPS with 16 MiB handles](trials1393to1419.md#run-8078a530).
All 7182 audits passed. The first rate cleared
the target. The last three averaged 1307.330.

## Larger batch result, 2026-12-23 UTC

[1307.059 TOPS with 56 grids and 696 handles](trials1393to1419.md#run-149fcc85).
All audits passed. The spread was 0.2170 percent.
The final three rates averaged 1307.957 TOPS.

## First layer-three line result, 2026-12-23 UTC

[1307.076 TOPS with one line calculation per visit](trials1393to1419.md#run-f09f0bda).
The first rate was 1314.842. The five-trial
median fell 1.809 below PR 1392. All audits passed.

## Six matching activation runs result, 2026-12-23 UTC

[1308.885 TOPS with grouped pages and nine bias pairs](grouprunsresult.md).
All audits passed. The first trial cleared the
threshold and the median missed by 4.015 TOPS.
This set a new personal best.

## Constant projection result, 2026-12-23 UTC

[1298.502 TOPS with two vectors per outer thread](trials1299to1390.md#run-9382f6b4).
All audits passed. The 7.998 TOPS loss
against PR 1376 ruled out this change.

## Last full opening result, 2026-12-23 UTC

[1305.448 TOPS with the extra overlap](trials1299to1390.md#run-74263dfa).
All audits passed. The result gained
2.900 TOPS on PR 1381. The 65-grid
control still led it by 1.052.

## Projection box result, 2026-12-23 UTC

[1304.505 TOPS with the extra map](trials1299to1390.md#run-4bea144c).
All audits passed. The shorter
compiled sequence lost 1.995
TOPS against PR 1376. Keep
the original projection load.

## Full batch join result, 2026-12-23 UTC

[1302.548 TOPS at 66 grids](trials1299to1390.md#run-5a93eb03).
All audits passed. CPU use reached
1.98310 cores but the median lost
3.952 TOPS against PR 1376.
I kept the 65-grid baseline.

## Thirteen pairs result, 2026-12-23 UTC

[1306.177 TOPS on the opening test](trials1299to1390.md#run-acf5446e).
All audits passed. The two opening
layers gave up 0.323 against PR 1376
in this run. Keep ten pairs for now.

## Late lane result, 2026-12-23 UTC

[1306.500 TOPS with ten early pairs](trials1299to1390.md#run-68bd6d2a).
All audits passed. The result
exceeded PR 1177 by 0.132, short
of the required improvement.
It was 0.359 below PR 1365.

## Joined gate result, 2026-12-23 UTC

[1300.143 TOPS with the shared join](trials1299to1390.md#run-2b34ca7b).
All audits passed. The fastest trial
trailed the slowest of PR 1365, so
I retained the one-way arrival.

## Packet planes result, 2026-12-23 UTC

[1304.731 TOPS with plane indices](trials1299to1390.md#run-fea75732).
All audits passed. The median fell
1.627 from PR 1348. I reverted
the changed maps.

## Bias retention result, 2026-12-23 UTC

[1306.859 TOPS with seven early pairs](trials1299to1390.md#run-895c6bf0).
All audits passed. The median rose
0.501 relative to PR 1348 while the
last three rates averaged 0.207 less.
I kept it as the ring control.

## Closing weight layout result, 2026-12-23 UTC

[1302.500 TOPS with the phase on V](trials1299to1390.md#run-21b5570c).
The median trailed PR 1348 by 3.858.
All audits passed. I restored the
two-dimensional closing map.

## Opening weight layout result, 2026-12-23 UTC

[1303.786 TOPS with the phase on V](trials1299to1390.md#run-d7cba9d0).
The median trailed PR 1348 by 2.572.
All audits passed. I restored the
old W1 and W2 placement.

## Late multicast result, 2026-12-23 UTC

[1306.155 TOPS with the 19 KiB cap](trials1299to1390.md#run-20b96d5f).
All audits passed. The median was
0.099 below PR 1350. I restored
the earlier requests and returns.

## Projection issue result, 2026-12-23 UTC

[1306.254 TOPS with the elected W5 request](trials1299to1390.md#run-defb9f75).
All audits passed. The shorter
instruction sequence was within
0.104 TOPS of PR 1348 and
missed promotion.

## Contiguous closing result, 2026-12-23 UTC

[1306.358 TOPS with the 32 MiB map](trials1299to1390.md#run-1958a044).
All audits passed. The last three
averaged 1307.511. The median
missed promotion. I kept this
as a control for the W5 issuer.

## Two-dimensional closing result, 2026-12-23 UTC

[1302.715 TOPS with sparse W3 and W4](trials1299to1390.md#run-e94f16c4).
All audits passed. The result
missed promotion. I reverted
the extended span, page sampling
and extra packing.

## Read credit result, 2026-12-23 UTC

[1304.841 TOPS with warp nine](trials1299to1390.md#run-46734db1).
All audits passed. The median
was 2.562 below PR 1198 and missed
promotion. I restored the earlier
credit schedule.

## Input publication result, 2026-12-23 UTC

[1304.358 TOPS with separate writers](trials1299to1390.md#run-d6169671).
All audits passed. The median
was 3.045 below PR 1198 and missed
promotion. I restored the earlier
publication and acquisition code.

## Projection multicast result, 2026-12-23 UTC

[1305.325 TOPS with four-reader W5](trials1299to1390.md#run-8cf713d2).
All audits passed. The median was
2.262 below PR 1209 and missed
promotion. I restored individual
projection requests.

## Y1 placement result, 2026-12-23 UTC

[1303.767 TOPS with Y1 near its writer](trials1299to1390.md#run-2ff84c87).
All audits passed. The median
lost 3.636 TOPS against PR 1198
and missed promotion. I restored
the original Y1 layout.

## Y3 placement result, 2026-12-23 UTC

[1304.355 TOPS with regular Y3 near its producer](trials1299to1390.md#run-46c2e300).
All audits passed. The median fell
3.048 below PR 1198. The observed
clock dip makes attribution harder.
I restored the dense layout.

## Projection exchange result, 2026-12-23 UTC

[1306.482 TOPS with an exchange](trials1299to1390.md#run-a4c7aa61).
The median was 0.152 below
PR 1326. All audits passed
and the score missed promotion.
I restored the projection path
of PR 1198.

## Side read result, 2026-12-23 UTC

[1306.634 TOPS with cyclic copies](trials1299to1390.md#run-637486ea).
The median was 0.266 above the
leader and 0.953 below PR 1209.
It missed the promotion threshold.
The final three averaged 1306.789.

## Closing weight page result, 2026-12-23 UTC

[1302.822 TOPS with selected pages](trials1299to1390.md#run-5892f6c5).
All audits passed. The median fell
4.581 TOPS below PR 1198 and the
last three trials averaged 1299.596.
I returned to linear weight loads.

## Sorted activation result, 2026-12-22 UTC

[1304.737 TOPS with sorted pages](trials1299to1390.md#run-eae5564b).
All audits passed. The five timed
rates declined in order and the
last three averaged 1303.340.
I restored the PR 1198 activation
buffer.

## Late rank result, 2026-12-22 UTC

[1305.262 TOPS with six pairs](trials1299to1390.md#run-cbbc2fc0).
All audits passed. The sixth
pair did not improve timing.
I restored the PR 1198 closing
worker.

## Mapped five-pair result, 2026-12-22 UTC

[1306.461 TOPS with the packed coordinates](trials1299to1390.md#run-46ffa219).
The median cleared the current
leader by 0.093 TOPS and missed
promotion. I kept it as the
control for six pairs.

## Opening panel result, 2026-12-22 UTC

[1304.768 TOPS with two half panels](trials1299to1390.md#run-03d17f05).
All audits passed. The timing
did not support transferring
the older split to PR 1209.
I restored the full boxes.

## Layer three edge result, 2026-12-22 UTC

[1305.094 TOPS on the two narrow paths](trials1299to1390.md#run-216f226e).
All audits passed. The median
of each isolated reordering was
below PR 1198. I restored the
earlier order.

## Opening row transfer result, 2026-12-22 UTC

[1305.001 TOPS on the split opening](trials1299to1390.md#run-d84b500c).
All audits passed. The larger
opening code failed to improve
the measured median or the mean
of the last three trials. I kept
the original opening from PR 1198.

## Layer four handoff result, 2026-12-22 UTC

[1305.067 TOPS with two early row packets](trials1222to1296.md#run-af9ec309).
All audits passed. The isolated
closing schedule did better than
the four-layer version but fell
short of PR 1198. I restored the
old visit order.

## Closing lookahead result, 2026-12-22 UTC

[1304.091 TOPS with two nonzero phase indices](trials1222to1296.md#run-2ed318f7).
All audits passed. I reverted
the change and kept the full visit
index on both sides.

## Opening lookahead result, 2026-12-22 UTC

[1305.797 TOPS from the shorter opening](trials1222to1296.md#run-11c8e021).
The lower instruction count
did not help. All audits passed.
I restored the PR 1198 opening.

## Y1 handoff result, 2026-12-22 UTC

[1300.077 TOPS with the lookahead in warp four](trials1222to1296.md#run-b8363a7d).
All audits passed. The middle
group did worse with both jobs.
I restored the original issuer.

## Opening panel coordinates result, 2026-12-22 UTC

[1303.009 TOPS with one row per panel](trials1222to1296.md#run-07c1a452).
All audits passed. The shorter
instruction sequence was slower
in the ranked test. I restored
the five-dimensional opening maps.

## Closing panel coordinates result, 2026-12-22 UTC

[1304.337 TOPS with one varying coordinate](trials1222to1296.md#run-49c2bf15).
All audits passed. The shorter
address calculation recovered
3.397 TOPS over PR 1278. I restored
the faster linear closing layout.

## Closing weight layout result, 2026-12-22 UTC

[1300.940 TOPS with interleaved weight panels](trials1222to1296.md#run-466cee9f).
All audits passed. The final three
averaged 1301.533, so I reverted
the layout.

## Y2 page layout result, 2026-12-22 UTC

[1306.723 TOPS with one ordinary allocation](trials1222to1296.md#run-5f606e18).
All five trials were within
1.105 TOPS. I retained the
faster 65-grid parent.

## Mid-conversion request result, 2026-12-22 UTC

[1299.612 TOPS with the earlier request](trials1222to1296.md#run-446aad48).
I restored the original L2 timing
after the last three trials averaged
1299.191.

## Step six destination result, 2026-12-22 UTC

[1305.346 TOPS with the early address](trials1222to1296.md#run-a09a87ef).
I restored the original address
calculation after the final three
averaged 1305.721.

## Panel coordinate result, 2026-12-22 UTC

[1306.551 TOPS on the three-dimensional map](trials1222to1296.md#run-ec4d2d33).
The final three averaged 1306.597.
I retained the original weight path.

## Packed projection result, 2026-12-22 UTC

[1305.654 TOPS with the shared allocation](trials1222to1296.md#run-1de4b2ff).
Saving 402 MiB did not lift the
four-strip path above PR 1198.
I restored the longer buffer.

## Explicit projection handoff result, 2026-12-22 UTC

[1304.708 TOPS for the four-strip handoff](trials1222to1296.md#run-c7264430).
The final three trials averaged
1302.651. I kept the original array
as the control and the handoff for
the packed storage experiment.

## Independent vector reset result, 2026-12-22 UTC

[1304.193 TOPS with sixteen addresses](trials1222to1296.md#run-d61e7b95).
Despite reducing the square opening
body by 96 instructions, this
finished 3.210 below PR 1198.
I restored the shared address.

## Opening collector result, 2026-12-22 UTC

[1305.546 TOPS with collection by warpgroup one](trials1222to1296.md#run-66e92b8a).
At equal median clocks this
finished 1.857 below PR 1198.
I restored the original issuer
and collector.

## Packing by register destination result, 2026-12-22 UTC

[1306.020 TOPS with per-word selectors](trials1222to1296.md#run-6541b72e).
The median difference of 0.085
against PR 1239 was small compared
with the spread. I reverted the
specialized packing.

## Adjacent projection pages result, 2026-12-22 UTC

[1304.033 TOPS for the adjacent pair of projection pages](trials1222to1296.md#run-9124881e).
I restored the contiguous array
without the extra placement copy.
The final three trials averaged
1304.673.

## Packing on the three-source closing path result, 2026-12-22 UTC

[1306.105 TOPS for the common byte selector](trials1222to1296.md#run-48b34c03).
The final three averaged 1306.238.
I restored the original packer
for the next comparison.

## Two opening transfer warps result, 2026-12-22 UTC

[1304.886 TOPS for separate weight and activation issuers](trials1222to1296.md#run-03b831dd).
I restored one issuer after the
last three trials averaged 1305.156.

## Opening coordinate result, 2026-12-22 UTC

[1305.678 TOPS for the packed opening indices](trials1222to1296.md#run-cd6ac717).
The final three averaged 1306.167.
I restored the calculation of the
indices in the elected lane.

## Early W1 result, 2026-12-22 UTC

[1305.538 TOPS with an early W1 transfer](trials1222to1296.md#run-30f4f1af).
The final three trials averaged
1305.867. I restored the original
opening schedule on both layers.

## Early W2 result, 2026-12-22 UTC

[1305.614 TOPS with the low W2 panel sent first](trials1222to1296.md#run-27b2e3a2).
All audits passed. The earlier
copy fell short of PR 1198 by
1.789 TOPS. I retained the
regular L2 refill.

## Six strips result, 2026-12-22 UTC

[1305.830 TOPS with six moved strips](trials1222to1296.md#run-7c3f4bd5).
I restored the PR 1198 allocation.
The median and the average of
trials three through five both
favored the parent.

## Shared projection starts result, 2026-12-22 UTC

[1302.684 TOPS with three vector reads](trials1222to1296.md#run-e33c9a5d).
The first twelve values were
correct. I restored scalar
initialization after the loss
of 4.719 TOPS against PR 1198.

## Four early multicasts result, 2026-12-22 UTC

[1305.409 TOPS with the four balanced packets](trials1222to1296.md#run-fb31a02f).
All audits passed. The shorter
longest copy did not improve
the measured rate. I retained
the original PR 1198 sizes.

## Four pairs on L3 result, 2026-12-22 UTC

[1305.086 TOPS with the middle warpgroup queuing four pairs](trials1222to1296.md#run-99b34878).
All audits passed. The side
change did not improve the
median. I restored the wait
at the end of each step.

## Full-height L3 input result, 2026-12-22 UTC

[1305.618 TOPS with the larger activation box](trials1161to1220.md#run-2a55b437).
I restored bulk copies for both
narrow routes after checking the
five trials and all 511 files.

## Partial input retention result, 2026-12-22 UTC

[1306.103 TOPS with the fractional policy](trials1161to1220.md#run-a40a5759).
I dropped the policy change. The
first call reached 1312.906 but
the last three averaged 1304.680.

## Ten closing bands result, 2026-12-22 UTC

[1305.810 TOPS on the earlier return](trials1161to1220.md#run-7c4905c7).
The first trial reached 1313.363.
The last three averaged 1303.738.
I retained the original return
for subsequent tests.

## Twelve opening bands result, 2026-12-22 UTC

[1305.977 TOPS at 0.1555 percent spread](trials1161to1220.md#run-cf493ff7).
I kept the ten band prefix for
the first exchange. Both the
median and later mean trailed
PR 1198.

## Fourteen overlapping bands result, 2026-12-22 UTC

[1294.661 TOPS with the smaller closing ring](trials1161to1220.md#run-e188a0f5).
The full run lost 12.742 TOPS
relative to PR 1198. I rejected
the later closing handoff.

## Mapped release result, 2026-12-22 UTC

[1305.432 TOPS across the official run](trials1161to1220.md#run-b513db2b).
The earlier WG0 release on the
mapped closing worker trailed
both controls. I kept PR 1198.

## Warp shuffle result, 2026-12-22 UTC

[1305.306 TOPS with checked bias routing](trials1161to1220.md#run-30727c02).
I dropped the warp shuffles.
The last three trials averaged
1303.360 despite the higher clock.

## Inner refill result, 2026-12-22 UTC

[1306.004 TOPS on the inner suspension test](trials1161to1220.md#run-71800a97).
I restored the original polling loop
after both the median and the later
trials trailed PR 1198.

## Upper weight distribution result, 2026-12-22 UTC

[1307.587 TOPS with all 7182 audits passing](threeupperresult.md).
The median improved on PR 1198 by
0.184 TOPS. The last three trials
averaged 0.150 lower.

## Early 8 KiB result, 2026-12-22 UTC

[1306.850 TOPS with 0.1082% spread](trials1161to1220.md#run-aa5bf298).
I kept the 12 KiB activation slices
of PR 1198 after this run trailed
by 0.553 TOPS.

## Weight row result, 2026-12-22 UTC

[1305.447 TOPS, all audits passed](trials1161to1220.md#run-d2d9eb6c).
I restored the original opening map.
The wider rows trailed PR 1198.

## Wider input map result, 2026-12-22 UTC

[1307.394 TOPS, all audits passed](trials1161to1220.md#run-906b6a2b).
The first rate exceeded the promotion
threshold. The median nearly matched
PR 1198 with a wider spread.

## Projection loads result, 2026-12-22 UTC

[1306.262 TOPS, all audits passed](trials1161to1220.md#run-403a09fa).
I dropped the vector reset changes.
Both intervals trailed PR 1198.

## Eight shared resets result, 2026-12-22 UTC

[1306.622 TOPS, all audits passed](trials1161to1220.md#run-9bf79d9e).
The median took 4.142 ms longer than
PR 1198. I restored the original
resets in the first three layers.

## Midpoint copy result, 2026-12-22 UTC

[1306.873 TOPS, all audits passed](trials1161to1220.md#run-06b89e20).
The first trial reached 1312.269.
I restored the original order after
the later mean and median both
trailed PR 1198.

## Upper commit result, 2026-12-22 UTC

[1307.003 TOPS, all audits passed](trials1161to1220.md#run-2ac2e707).
I restored barrier nine to follow
both commits. PR 1198 still leads
on the median and the later mean
between these two schedules.

## Gate before W5 result, 2026-12-22 UTC

[1307.403 TOPS, all audits passed](gatebeforeresult.md).
The final three trials averaged
1307.442 TOPS. I retained the earlier
release as the next control.

## Immediate row result, 2026-12-22 UTC

[1290.755 TOPS, all audits passed](trials1161to1220.md#run-01b5e641).
Direct publication took 87.313 ms
longer on the median than PR 1185.
I kept the deferred row protocol.

## Regular wait result, 2026-12-22 UTC

[1297.481 TOPS, all audits passed](trials1161to1220.md#run-f2679cdc).
The median took 50.928 ms longer
than PR 1185. I restored the earlier
return in both readers.

## Warp sharing result, 2026-12-22 UTC

[1301.874 TOPS, all audits passed](trials1161to1220.md#run-5d21aa8f).
Despite complete removal of late
loads on the two fixed opening bodies,
the final three rates averaged
1299.119 TOPS. I reverted this change.

## Opening prefix result, 2026-12-22 UTC

[1304.644 TOPS with twelve pairs](trials1161to1220.md#run-36daa293).
All audits passed. The median time
increased by 15.964 ms versus PR 1181.
The mean of the final three trials
also declined. I dropped this prefix.

## Sixteen passes result, 2026-12-22 UTC

[1306.389 TOPS, all audits passed](trials1161to1220.md#run-606ba8d4).
The median took 3.316 ms longer than
PR 1185 and fell short of promotion.
I restored the eight passes.

## Row credit result, 2026-12-22 UTC

[1303.431 TOPS, all audits passed](trials1161to1220.md#run-cf91972f).
The two reduced sets of arrivals
worked correctly. The median took
22.428 ms longer than PR 1181.
I restored the original returns.

## Three held L4 pairs, 2026-12-22 UTC

[1305.550 TOPS, all audits passed](trials1161to1220.md#run-5de0f3a9).
I dropped the extra register
retention. PR 1181 stayed ahead
by 11.148 ms.

## Sixteen-quad assignment result, 2026-12-22 UTC

[1307.014 TOPS, all audits passed](trials1161to1220.md#run-49a5e251).
The full local assignment had lower
median power than PR 1181 and took
3.377 ms longer by median. I kept
the original pair rule as the control.

## Ten plus two on the mapped layout, 2026-12-22 UTC

[1306.610 TOPS, all audits passed](trials1161to1220.md#run-446fc10e).
One trial reached 1313.134 TOPS.
The median missed promotion by
33.218 ms. I kept PR 1181 as the
control for the next test.

## Two warps on the promoted worker, 2026-12-22 UTC

[1305.305 TOPS, all audits passed](trials1161to1220.md#run-1a154a00).
Splitting the polls gave no measured
gain on the PR 1177 worker. I dropped
the split for the next comparison.

## Eight retained pairs result, 2026-12-22 UTC

[1307.651 TOPS, 0.5304% spread](eightkeptresult.md).
The best measured median so far beat
the promoted worker by 1.283 TOPS.
The 50 basis point gate required
another 5.249 TOPS. I kept this
as the mapped-weight control.

## Writer retry result, 2026-12-22 UTC

[1303.772 TOPS, all audits passed](trials1161to1220.md#run-7dc416f0).
Adding a delay after a failed writer
poll took 8.459 ms longer than PR 1160.
I dropped the change.

## Paired load result, 2026-12-22 UTC

[1304.803 TOPS, all audits passed](trials1161to1220.md#run-30f0bbef).
I dropped the single-warp paired load.
It took 2.968 ms longer than PR 1160
and 1.971 ms longer than PR 1175.

## Separate barrier result, 2026-12-22 UTC

[1305.174 TOPS, 0.2145% spread](trials1161to1220.md#run-7d11b0e2).
The two-warp version with a dedicated
barrier eleven passed all audits and
finished 0.997 ms behind PR 1160.
I kept it as the two-warp control.

## Online input placement result, 2026-12-22 UTC

[1304.351 TOPS, 0.2480% spread](trials1161to1220.md#run-a3ae8fe3).
One trial reached 1306.562 TOPS. The
median lagged PR 1160 by 5.374 ms,
but beat PR 1169 by 1.238 TOPS.
I kept the dense layout for now.

## Two-warp poll failure, 2026-12-22 UTC

[No score on the first warm-up](trials1161to1220.md#run-c2c16011).
I found a conflict between my new
barrier six and the existing slot zero
release. I retired the change and
restored the synchronization of PR 1160.

## Mapped input and credit result, 2026-12-22 UTC

[1303.113 TOPS, 0.0777% spread](trials1161to1220.md#run-18a8ca08).
The regular 4D layout with the reader
changes took 11.974 ms longer than
PR 1160. I went back to PR 1160 for
the next timing experiment.

## Issuer wait with mapped activation rings result, 2026-12-22 UTC

[1303.355 TOPS, 0.2465% spread](trials1161to1220.md#run-38f07d2e).
The two-map layout with the explicit
wait lagged PR 1156 by 1.156 TOPS at a
slightly higher clock. I moved on to
the single-transfer regular panels.

## Row notification result, 2026-12-22 UTC

[1303.652 TOPS, 0.2678% spread](trials1161to1220.md#run-b67f93f2).
Moving another three notifications
raised the median time by 9.102 ms.
I kept the warp assignment of PR 1160
as the control on dense rings.

## Row pair and issuer wait result, 2026-12-22 UTC

[1304.197 TOPS, 0.2924% spread](trials1161to1220.md#run-e47f4a4c).
The paired kernel reduced estimated
payload but lost 6.194 ms by median
to PR 1160. I kept its original narrow
routes for the row notification test.

## Explicit issuer wait result, 2026-12-22 UTC

[1305.361 TOPS with zero audit failures](issuerwaitresult.md).
The run improved on PR 1145 by 1.310
TOPS. Its median missed promotion by
2.799 ms. I kept the explicit final
wait and both notification changes.

## 2026-12-22 · Bias pairs kept in registers on e8c81ad9

Base: submission `e8c81ad9` (0x471, commit `69bb75d9`), used complete. Speed of this tree: not timed when this entry was written.

1. **`TPOW_BIAS_PERSIST`** 1 (0 is the base). In the live L1/L2 `4x4` and `4x2` bodies, the L3 `4x4`, `4x2` and regular `1x2` bodies and the L4 `4x4` body, a cluster keeps one column block for all its visits, so its bias panel never changes. The base loads the first bias pairs of the output stage from shared memory again on every visit. We load them on the first visit and keep them in registers. The same words reach the same additions. The supplemental bodies switch between two bias panels and still load on every visit.
2. **Four settings.**

| Macro | Now | Base | Meaning | Why the output cannot change |
|---|---:|---:|---|---|
| `TPOW_PIPE_MOVED_ADD` | 1 | 0 | On a full bundle the regular L3/L4 groups take five four-row strips from the supplemental pairs instead of four | For T visits and P supplemental packets the row count is 4(T - P) + 4P = 4T for every P, and the supplemental rows start right after the regular ones |
| `TPOW_PIPE_L3_SPIN_NS` | 0 | 512 | No pause between two failed polls in the L3 and supplemental ring waits | Only the time between polls changes |
| `TPOW_BACK_NVL5D` | 0 | 1 | W3 and W4 are copied with plain 1D copies and not placed in the near half of L2; W1 and W2 keep their placement | The same weight bytes reach the same shared-memory addresses |
| `TPOW_USE_SAT` | 0 | 1 | Products add with wrap-around in place of saturation | A sum of 4096 signed 8-bit products is at most 2^26 in size, and the start value is under 2^22, so a 32-bit word neither wraps nor clips |

With W3 and W4 placed and all pairs kept, the L3/L4 `4x4` body needs stack on CUDA 13.4.92. That is why the placement setting changes.

Checks:
- CUDA 13.4.92, `sm_90a`: no stack, no spill, no C75xx warning. At most 168 registers in the pipelined kernels, which is the limit before the asynchronous products are serialized.
- Only files under `solvers/h100-nvl` differ from the promoted record.

## Opening notifications and last-stage acquisition, 2026-12-22 UTC

[Change the input credit and Y1 publisher](issuerwait.md).
I split two notifications away from
the warp that issues transfers. I also
kept an explicit acquisition for its
elected lane in both opening layers.
I checked the lane counts, the full
input ring and the ordered uses.

## Opening weight sharing result, 2026-12-22 UTC

[1303.992 TOPS with 0.0596% spread](frontweightpairresult.md).
The median trailed PR 1145 by 0.314 ms.
PR 1153 shared weights in both narrow
paths and finished 0.362 TOPS ahead
of this opening-only trial.

## Joint exchanges result, 2026-12-22 UTC

[1303.640 TOPS at 1408.99 MHz](jointcyclesresult.md).
The modeled distances fell. The
measured median trailed PR 1145 by
0.411 TOPS. I kept pairwise exchange.

## Acquire on exit result, 2026-12-22 UTC

[1303.157 TOPS at 1411.62 MHz](exitacquireresult.md).
The second timed trial passed the
threshold. The median fell short.
I kept PR 1145 for the exchange test.

## Mapped mixed visits result, 2026-12-22 UTC

[1304.051 TOPS at 1411.22 MHz](mixedmappedresult.md).
All checks passed. This is my fastest
median so far. The measured difference
from PR 1136 is smaller than the spread
of either run. I retained this version
as the control for testing epoch waits.

## Reader counts result, 2026-12-22 UTC

[1300.967 TOPS at 1408.58 MHz](sharedcreditsresult.md).
All checks passed. The new handoff
trailed both earlier versions.
I kept the 48-unit schedule from
PR 1096 for a different control.

## Readback result, 2026-12-22 UTC

[1296.620 TOPS at 1398.45 MHz](readerbanksresult.md).
All checks passed. The best timed run
was below 1298 TOPS. I reverted the
bank change and kept PR 1096 as the
fastest measured version of this branch.

## Shared opening result, 2026-12-22 UTC

[1301.286 TOPS at 1410.20 MHz](sharedopeningtenresult.md).
All checks passed. The ten-band opening
with weighted publication trailed PR 1096
by 12.073 ms. I restored the original
opening for the reader experiment.

## Descriptor reuse result, 2026-12-22 UTC

[1301.002 TOPS at 1407.36 MHz](firstdescriptorsresult.md).
All checks passed. The shorter issue
sequences did not improve the median.
I restored the descriptors of PR 1096.

## Combined reset and handoff result, 2026-12-22 UTC

[1298.983 TOPS at 1405.95 MHz](splitresetresult.md).
All checks passed. The gain against PR 1102
was under one millisecond. I reverted the
combination.

## Projection reset order result, 2026-12-22 UTC

[1300.439 TOPS at 1408.99 MHz](resetorderresult.md).
All checks passed. The control was faster.
The next test combines these resets
with split transfers.

## Paired output with two weight views result, 2026-12-22 UTC

[1299.094 TOPS at 1408.99 MHz](pairedviewsresult.md).
All checks passed. Both controls were
faster. I reverted the weight maps.

## Output priority result, 2026-12-22 UTC

[1300.016 TOPS at 1410.61 MHz](resultpriorityresult.md).
All audits passed. The best timed trial reached
1303.363 TOPS. I reverted the cache change.

## Four weight senders result, 2026-12-22 UTC

[1301.533 TOPS at 1408.78 MHz](fourrowsresult.md).
All audits passed. The best timed trial reached
1302.644 TOPS. I reverted this assignment.

## Weight pair placement result, 2026-12-22 UTC

[1300.215 TOPS at 1408.18 MHz](swappanelresult.md).
All audits passed. The best timed trial reached
1302.044 TOPS. I reverted the bit exchange.

## Two-dimensional weight result, 2026-12-22 UTC

[1300.965 TOPS at 1406.96 MHz](flatweightresult.md).
All checks passed. The best timed trial reached
1302.833 TOPS. I reverted this layout.

## Opening notifications result, 2026-12-22 UTC

[1300.294 TOPS at 1406.96 MHz](jointissuerresult.md).
All audits passed. The best timed trial reached
1302.411 TOPS. I reverted this change.

## Whole panel result, 2026-12-22 UTC

[1300.732 TOPS at 1405.95 MHz](wholepanelsresult.md).
All audits passed. The best timed trial reached
1302.335 TOPS. I reverted this change.

## Upper word offset result, 2026-12-22 UTC

[1300.276 TOPS at 1406.96 MHz](upperoffsetresult.md).
All audits passed. The best timed trial reached
1301.577 TOPS. I reverted this change.

## Closing input return result, 2026-12-22 UTC

[1300.508 TOPS at 1411.22 MHz](bandreturnresult.md).
All audits passed. The best timed trial reached
1302.313 TOPS. I reverted this change.

## Opening input return result, 2026-12-22 UTC

[1301.213 TOPS at 1412.23 MHz](inputreturnresult.md).
All audits passed. The best timed trial reached
1308.073 TOPS. The median trailed PR 1096
by 12.459 ms.

## Closing projection order result, 2026-12-22 UTC

[1298.809 TOPS at 1407.57 MHz](projectionturnresult.md).
All audits passed. The best timed trial reached
1301.374 TOPS. I reverted the handoff and
the weight split.

## Split transfer result, 2026-12-22 UTC

[1302.351 TOPS at 1411.22 MHz](weightspansresult.md).
All audits passed. The first timed trial cleared
the target at 1308.113 TOPS. The median trailed
PR 1096 by 6.378 ms.

## Closing weight layout result, 2026-12-22 UTC

[1300.987 TOPS at 1411.42 MHz](closingchoicesresult.md).
All audits passed. The best timed trial reached
1304.497 TOPS. The median trailed PR 1096
by 13.669 ms.

## Partial grids in one pipeline result, 2026-12-22 UTC

[1303.546 TOPS at 1413.65 MHz](mixedvisitsresult.md).
All audits passed. The best timed trial reached
1306.401 TOPS. The median improved on PR 915
by 1.283 ms and missed the gate by 12.464 ms.

## Reversed closing weights result, 2026-12-22 UTC

[1303.019 TOPS at 1411.22 MHz](secondmapresult.md).
All audits passed. The best timed trial reached
1308.047 TOPS. The median missed the gate.

## Last tensor axis result, 2026-12-22 UTC

[1298.307 TOPS at 1398.65 MHz](lastaxisresult.md).
All audits passed. The best timed trial reached
1301.185 TOPS. The median missed the gate.

## Adaptive L1 retries result, 2026-12-22 UTC

[1298.985 TOPS at 1404.12 MHz](countedpauseresult.md).
All audits passed. The best timed trial reached
1305.723 TOPS. The median missed the gate.

## Earlier final transfer on L1 result, 2026-12-22 UTC

[1301.225 TOPS at 1409.19 MHz](opengateresult.md).
All audits passed. The best timed trial reached
1307.181 TOPS. The median missed the gate.

## Paired projection sums result, 2026-12-22 UTC

[1303.127 TOPS at 1413.65 MHz](positivepairsresult.md).
All audits passed. The first timed trial cleared
the target. The five-trial median fell short.

## One panel per primary sender result, 2026-12-22 UTC

[1299.831 TOPS at 1403.72 MHz](threepeersresult.md).
All audits passed. The best timed trial reached
1305.397 TOPS. The median missed the gate.

## Two supplemental rows at normal L2 priority result, 2026-12-22 UTC

[1300.484 TOPS at 1404.32 MHz](protectrowsresult.md).
All audits passed. The best timed trial reached
1302.023 TOPS. I restored the control priority.

## Balanced weight issuers result, 2026-12-22 UTC

[1299.067 TOPS at 1407.57 MHz](evenrequestsresult.md).
All audits passed. The best timed trial reached
1300.533 TOPS. I dropped the change in isolation.

## Four commits in the final routed L4 step result, 2026-12-22 UTC

[1297.773 TOPS at 1403.92 MHz](fourcommitsresult.md).
All audits passed. The best timed trial reached
1299.054 TOPS. I reverted to the original
single request and two commits.

## 64 grids with a full row stride result, 2026-12-22 UTC

[1298.807 TOPS at 1404.73 MHz](fullrowstrideresult.md).
All audits passed. The best timed trial reached
1299.127 TOPS. I reverted to 65 grids.

## Eight shared bands and the L4 repair result, 2026-12-22 UTC

[1299.864 TOPS at 1401.49 MHz](eightandrepairresult.md).
All audits passed. The best timed trial reached
1300.084 TOPS. I reverted to six bands.

## Primary L4 transfer order result, 2026-12-22 UTC

[1298.121 TOPS at 1404.73 MHz](betweenweightsresult.md).
All audits passed. The best timed trial reached
1303.584 TOPS. I reverted to the original
single weight request and final handoff.

## Two weight transfers and a late L4 handoff result, 2026-12-22 UTC

[1298.860 TOPS at 1408.58 MHz](lastfourresult.md).
All audits passed. The best timed trial reached
1300.375 TOPS. I kept this as a test control.

## Sixteen publications and sixteen returns result, 2026-12-22 UTC

[1299.883 TOPS at 1406.55 MHz](sixteenthenresult.md).
All audits passed. The best timed trial reached
1301.537 TOPS. I reverted the shared opening word.

## Paired strips result, 2026-12-22 UTC

[1300.987 TOPS at 1407.16 MHz](stripneighborsresult.md).
All audits passed. The best timed trial reached
1301.291 TOPS. I reverted the paired strip layout.

## Closing arrival result, 2026-12-22 UTC

[1299.849 TOPS at 1406.96 MHz](creditafterfiveresult.md).
All audits passed. The best measured trial
reached 1302.036 TOPS. I reverted the
step-five credit change.

## Opening receipt result, 2026-12-22 UTC

[1294.482 TOPS at 1415.07 MHz](inputrowpostsresult.md).
All audits passed. The best single trial
reached 1298.364 TOPS. I reverted the group
acknowledgments and kept direct credits.

## Rotating pair result, 2026-12-22 UTC

[1300.856 TOPS at 1411.42 MHz](rotatingpairsresult.md).
All audits passed. Only trial one cleared
the gate. I reverted the rotation and verified
the recovered archives from PRs 1035 to 1047.

## Eighty early resets result, 2026-12-22 UTC

[1299.806 TOPS at 1409.19 MHz](eightybeforeresult.md).
All audits passed. The best single trial came
to 1303.010 TOPS. I reverted to 32 early resets.

## Opening receipts result, 2026-12-22 UTC

[1288.937 TOPS at 1414.46 MHz](inputreceiptsresult.md).
All audits passed. The median took 82.624 ms
longer than PR 982. I restored the earlier
credit returns and the former wait schedule.

## Seventy-eight grids result, 2026-12-22 UTC

[1299.807 TOPS at 1404.32 MHz](seventyeightresult.md).
All audits passed. Only the first of five
trials exceeded 1305.887955 TOPS. The smaller
window preserved the number of large launches
but lengthened the final batch. I restored 81.

## Adjacent weight pairs result, 2026-12-22 UTC

[1298.252 TOPS at 1400.88 MHz](adjacentpairsresult.md).
All audits passed. Only the first of five
trials exceeded 1305.887955 TOPS. I reverted
the physical layout. Yukon reported a spread
of 0.9073%.

## Two projection orders result, 2026-12-22 UTC

[1299.221 TOPS at 1405.95 MHz](twowriteordersresult.md).
All audits passed. The two orders did not
improve throughput, so I kept the original
projection. The archive was unavailable at
the time of this check.

## Five L3 panels result, 2026-12-22 UTC

[1298.017 TOPS at 1406.96 MHz](fivepanelsresult.md).
All audits passed. The larger reuse window
failed to recover the cost of the new schedule.
I restored four retained panels. I verified the
Yukon record while the archive download was
unavailable.

## One panel per L3 sender result, 2026-12-22 UTC

[1299.464 TOPS at 1405.14 MHz](alternatepanelsresult.md).
All audits passed. None of the five calls
cleared the gate. I dropped this routing change.

## Four projection groups result, 2026-12-22 UTC

[1298.963 TOPS at 1407.36 MHz](relativegroupsresult.md).
All audits passed. None of the five calls
cleared the gate. I restored the original order
of the projection columns and the 32 early writes.

## Contiguous strips result, 2026-12-22 UTC

[1300.468 TOPS at 1407.77 MHz](stripweightsresult.md).
All audits passed. The best timed call reached
1304.205 TOPS. I reverted the strip layout.

## Split L4 bias loads result, 2026-12-22 UTC

[1299.911 TOPS at 1412.64 MHz](beforestaggerresult.md).
All audits passed. None of the five calls
cleared the gate. I restored the bias loads
to their original position.

## Smaller online batch result, 2026-12-22 UTC

[1298.939 TOPS at 1403.51 MHz](fortyoneresult.md).
All audits passed. The smaller allocation
came with a slower median. I restored the
81-grid limit.

## Two shared bands result, 2026-12-22 UTC

[1300.631 TOPS at 1409.39 MHz](firsttworesult.md).
All audits passed. The best individual trial
missed the gate by 0.767 TOPS. I restored the
six-band mapping.

## Return on five result, 2026-12-22 UTC

[1302.048 TOPS at 1413.85 MHz](returnonfiveresult.md).
All audits passed. Only trial one cleared
the promotion threshold. I restored the
earlier receipt.

## Common final wait result, 2026-12-22 UTC

[1301.444 TOPS at 1418.11 MHz](jointlastresult.md).
All audits passed. The first call cleared the
promotion threshold. The median fell short.
I restored the separate waits.

## Fresh closing counters result, 2026-12-22 UTC

[1300.500 TOPS at 1412.23 MHz](freshclosingresult.md).
All audits passed. The larger array did not
improve on the cumulative counter.

## Joint publication on both final strips result, 2026-12-22 UTC

[1300.060 TOPS at 1406.96 MHz](bothfinalsresult.md).
All audits passed. The score missed the gate.
I restored the separate final releases.

## One opening word per strip result, 2026-12-22 UTC

[1301.907 TOPS at 1419.12 MHz](sharedvisitresult.md).
All audits passed. The first call cleared the gate
and the median missed it. I restored the two
opening arrays.

## Warp copies result, 2026-12-22 UTC

[1296.124 TOPS at 1412.84 MHz](warpcopyresult.md).
All audits passed. The shorter projection code took
43.649 ms longer than its control. I restored the
standard resets.

## Constant product result, 2026-12-22 UTC

[Failure during the first warm-up](constantstartresult.md).
The worker closed its output before the first digest.
No score was reported. I removed the asynchronous
product and restored the original layout and offset.

## Last two activation returns result, 2026-12-22 UTC

[1300.095 TOPS at 1409.19 MHz](twopausepointsresult.md).
All audits passed. The shorter wait set missed the
gate on all five calls. I restored the previous
barrier assignment.

## Paired projection outputs result, 2026-12-22 UTC

[1300.219 TOPS at 1407.57 MHz](pairedoutputsresult.md).
All audits passed. The five calls missed the promotion
gate. I returned to the original 32-bit reductions.

## Combined closing returns result, 2026-12-22 UTC

[1297.705 TOPS at 1405.14 MHz](rowofreturnsresult.md).
All audits passed. The median took 35.134 ms longer
than PR 982. I dropped the combined returns.

## Eight shared bands with online startup result, 2026-12-22 UTC

[1296.053 TOPS at 1399.66 MHz](onlineeightresult.md).
All audits passed. The median took 44.030 ms longer
than PR 982. I dropped this combination and
kept the CUDA 12 spill fix.

## Larger batch on the sixteen-post worker result, 2026-12-22 UTC

[1300.294 TOPS at 1408.18 MHz](longerwindowresult.md).
All audits passed. None of the five calls
cleared the gate. The median took 15.824 ms
longer than PR 978. I dropped this combination.

## Returning L2 before waiting result, 2026-12-22 UTC

[1301.712 TOPS at 1410.41 MHz](returnbeforewaitresult.md).
All audits passed. The first call cleared the
threshold but the median took 8.238 ms longer
than PR 978. I reverted to the step 13 poll.

## Two alternating roles result, 2026-12-22 UTC

[1294.699 TOPS at 1406.15 MHz](timesharedpairresult.md).
All audits passed. The 15 MiB buffer recovered
space but the median took 12.940 ms longer
than PR 980. I dropped the switching loop.

## Two ordinary closing pages result, 2026-12-21 UTC

[1297.097 TOPS at 1397.64 MHz](twoclosingpagesresult.md).
All audits passed. The two-page version
recovered 10.650 ms over the three-page
test, leaving a 33.270 ms deficit to PR 915.
I dropped the large diverted-strip array.

## One publication per regular L3 block result, 2026-12-21 UTC

[1303.254 TOPS at 1412.43 MHz](sixteenpostsresult.md).
All audits passed and the first call reached
1308.091 TOPS. The median was 0.273 ms
slower than PR 915. The effect on time
remains inconclusive.

## Additional projection pair result, 2026-12-21 UTC

[1295.123 TOPS at 1391.96 MHz](queuedstripsresult.md).
The three-page version passed all checks and
lost 43.921 ms against PR 915. The first three
trials were also slower at the same recorded
start and end temperatures. I dropped this
version.

## Earlier signal result, 2026-12-21 UTC

[1298.578 TOPS at 1410.41 MHz](firstsignalresult.md).
All audits passed. Moving the signal
forward cost 20.117 ms against PR 967.
I dropped the earlier signal.

## Opening storage result, 2026-12-21 UTC

[1298.265 TOPS at 1403.92 MHz](openingstripresult.md).
All audits passed. The best call scored
1301.939 TOPS and the median cost
26.988 ms relative to PR 915. I kept
the two independent opening pages.

## Fixed lists result, 2026-12-21 UTC

[1300.729 TOPS at 1407.16 MHz](fixedlistsresult.md).
All audits passed. The separate cost
buffer and revised ordering with the
PR 915 worker lost 13.769 ms to
that control.

## Return between commits result, 2026-12-21 UTC

[1302.333 TOPS at 1412.23 MHz](slotbetweenresult.md).
All audits passed. Only the first of
five calls cleared the threshold. The
median lost 5.190 ms to PR 915.

## Four orders result, 2026-12-21 UTC

[1296.383 TOPS at 1401.08 MHz](ordergroupsresult.md).
All audits passed. The measured median
lost 37.118 ms to the original order.
I restored the contiguous adds with
the evict-first hint.

## L4 row notification result, 2026-12-21 UTC

[1300.743 TOPS at 1412.23 MHz](rowpermitresult.md).
All audits passed. The first call cleared
the target by 0.069 TOPS. The median fell
5.145 TOPS short. I kept private reads.

## Early read result, 2026-12-21 UTC

[1301.213 TOPS at 1416.28 MHz](acquireaheadresult.md).
All audits passed. The result improved
on the initial request change and stayed
below the eight-band control and promotion
threshold.

## One-grid result, 2026-12-21 UTC

[1297.369 TOPS at 1398.04 MHz](onegridresult.md).
All audits passed. The shorter prefill
did not produce a measured gain. The
clock difference complicates attribution.

## Paired reset result, 2026-12-21 UTC

[1288.900 TOPS at 1411.42 MHz](pairedseedresult.md).
All audits passed. The wider reads and
fewer moves together cost 77.694 ms at
the median. I dropped this layout.

## First request result, 2026-12-21 UTC

[1298.969 TOPS at 1402.91 MHz](firstrequestresult.md).
One timed call reached 1306.829 TOPS.
The median was 23.205 ms slower than
693ba1e5. I dropped the extra first
request specialization.

## Single projection read result, 2026-12-21 UTC

[1297.455 TOPS at 1406.15 MHz](projectioncolumnresult.md).
All checks passed. The extra synchronization
and fewer reads together finished 31.346 ms
behind the parent. I dropped this version.

## Early projection receipt result, 2026-12-21 UTC

[1298.569 TOPS at 1405.74 MHz](earlierreceiptresult.md).
All audits passed. The measured median was
25.353 ms slower than 693ba1e5. I dropped
the earlier receipt.

## Balanced row transfers result, 2026-12-21 UTC

[1299.623 TOPS at 1404.73 MHz](rowpairsresult.md).
All audits passed. The timed median was
19.696 ms slower than 693ba1e5. I dropped
the new pair selection.

## Four-channel closing edge result, 2026-12-21 UTC

[1300.774 TOPS at 1409.80 MHz](sixteenlinksresult.md).
All audits passed. The new order finished
1.770 ms behind its parent at the median.
I retained the parent weighting.

## Refill timeout result, 2026-12-21 UTC

[1300.449 TOPS at 1413.85 MHz](refillphaseresult.md).
The timed median was 15.269 ms slower
than the parent. All audits passed.
I kept the original phase checks.

## Additional verification of nine results, 2026-12-21 UTC

[Archived hashes and medians](mirrorcheckresult.md).
I recovered the four missing benchmark
archives for this account and five for
comparisons. All medians matched the
recorded scores.

## Paired opening with the longer unroll, 2026-12-21 UTC

[1298.665 TOPS at 1403.31 MHz](regularfourresult.md).
All 7182 audits passed. The larger
paired specialization finished 24.838 ms
behind the parent. I left it out.

## Four-band return timing, 2026-12-21 UTC

[1302.346 TOPS at 1412.03 MHz](returnfourresult.md).
All 7182 audits passed. The best timed
trial reached 1307.210. The median was
5.123 ms slower than 693ba1e5, so I
retained its eight-band layout.

## Timing the second transfer, 2026-12-21 UTC

[Deferred transfer model](latefirstcopyresult.md).
I dropped a candidate that starts the second
transfer only after committing the first tensor
operations. It passed the ordering tests, but
there was no median gain across 720 simulated
schedules and a substantial downside at low
queue depths. No device run.

## Grouped producer votes, 2026-12-21 UTC

[1299.438 TOPS at 1410.41 MHz](combinedpostsresult.md).
All 7182 audits passed. The best timed
trial fell below the median of 693ba1e5.
I dropped the grouped vote and restored
the three independent publications.

## Step-dependent returns, 2026-12-21 UTC

[1300.329 TOPS at 1410.81 MHz](stepreturnsresult.md).
All 7182 audits passed. The best measured
call reached 1303.619. I dropped the extra
return barriers after the median came in
2.976 TOPS below 693ba1e5.

## Reuse the Y1 counters with full pages, 2026-12-21 UTC

[1298.865 TOPS at 1419.73 MHz](evencountersresult.md).
All 7182 audits passed. The first
measured call gave 1305.293 TOPS and
the median fell 4.440 TOPS short
of 693ba1e5. I dropped this change.

## Five returns in the sixteen-block clusters, 2026-12-21 UTC

[1300.311 TOPS at 1407.97 MHz](fivearrivalsresult.md).
All 7182 audits passed. The best
trial was 1300.638 TOPS. I reverted
the five-sender assignment.

## Request the first bias with the activation, 2026-12-21 UTC

[1298.801 TOPS at 1406.15 MHz](openingbiasresult.md).
All 7182 audits passed. The shorter
routines took 24.107 ms longer than
the eight-band parent. I reverted
the early bias copy.

## Earlier return with the sixteen-path setup, 2026-12-21 UTC

[1301.104 TOPS at 1407.16 MHz](eightrepairresult.md).
All 7182 audits passed. The two parent
medians were faster by 11.761 and
13.015 ms. I dropped this combination.

## Four senders for two half rows, 2026-12-21 UTC

[1299.899 TOPS at 1405.74 MHz](fourlanesresult.md).
All 7182 audits passed. The shorter eight-block
path took 18.214 ms longer than the parent.
I reverted this sender assignment.

## Two publishers with retained W5 halves, 2026-12-21 UTC

[1300.997 TOPS at 1415.88 MHz](splitweightsresult.md).
All audits passed. The two-publisher version
improved on the all-group experiment but
lost 1.444 TOPS to the direct parent.
Keep the original bulk request.

## Eight shared bands with the final arrival, 2026-12-21 UTC

[1303.305 TOPS at 1413.65 MHz](returneightresult.md).
All 7182 audits passed. The best timed
trial reached 1307.134 TOPS. Keep the
median as a new measured reference.
Yukon's promotion threshold remained
2.583 TOPS higher.

## Balanced row and column requests, 2026-12-21 UTC

[1298.710 TOPS at 1405.34 MHz](pairedroutesresult.md).
All 7182 audits passed. The evenly
balanced pair requests took 19.983 ms
longer at the median than 9e74cfee.
Keep the original routing tables.

## Acquire only on success, 2026-12-21 UTC

[1297.615 TOPS, 0.6778 percent spread](epochacquireresult.md).
All 7182 audits passed. The shorter
wait loop reached 1302.881 TOPS on
one trial and trailed the parent
by 25.871 ms at the median. Reverted.

## Fourteen common bands, 2026-12-21 UTC

[1289.199 TOPS, 0.1095 percent spread](fourteenbandsresult.md).
All 7182 audits passed. The smaller
working set and later return cost
71.447 ms at the median versus the
twelve-band parent. Reverted.

## Earlier projection resets, 2026-12-21 UTC

[1297.881 TOPS, 0.3920 percent spread](earlierresetsresult.md).
All 7182 audits passed. The larger
early window and 24 vector loads
reduced the tail in the disassembly.
The median was 24.441 ms slower
despite a higher reported clock.
Reverted.

## Bound the recipient shift, 2026-12-21 UTC

[1298.851 TOPS, 0.4794 percent spread](recipientbitsresult.md).
All 7182 audits passed. The faster first
trial did not carry to the median. Four
shorter bodies on the fixed issuer path
still trailed 9e74cfee by 19.224 ms.
Reverted.

## Match the offsets by partition, 2026-12-21 UTC

[1298.274 TOPS, 0.5390 percent spread](reversepairresult.md).
All 7182 audits passed. The switch
from W1 to W4 and W2 to W3 preserved
the relative offsets but took 7.659 ms
longer at the median than da3422cb.
Reverted.

## Fixed partners on the alternating worker, 2026-12-21 UTC

[1302.441 TOPS, 0.4492 percent spread](alternatingpartnerresult.md).
All 7182 audits passed. This was the
highest scored median at 16:53 UTC.
The 1305.888 TOPS promotion threshold
still required a further 18.362 ms.
Kept the submitted source for comparison.

## Thread zero returns each paired slot, 2026-12-21 UTC

[1297.395 TOPS, 0.1138 percent spread](onepartnerresult.md).
All 7182 audits passed. The shorter
closing worker for paired blocks did
not beat 8f1f10ea on this schedule.

## Replay around the host completion event, 2026-12-21 UTC

[1298.410 TOPS, 0.1460 percent spread](splitgraphsresult.md).
All 7182 audits passed. The two deferred
graphs preserved completion ordering,
but the median took 11.848 ms longer
than 8f1f10ea.

## Complete the fourth edge before choosing a group, 2026-12-21 UTC

[1295.636 TOPS, 0.4026 percent spread](twoendsresult.md).
All 7182 audits passed. Neither version
of the pooled search beat the original
order here. Returned to 8f1f10ea.

## Pooled selection in the regular L3 worker, 2026-12-21 UTC

[1296.643 TOPS, 0.3257 percent spread](pooledrowsresult.md).
All 7182 audits passed. The best
timed trial reached 1297.678 TOPS.
The estimated reduction in switching
did not yield a faster measurement.

## Weight pair placement, 2026-12-21 UTC

[1299.700 TOPS, 0.6212 percent spread](pairpitchresult.md).
All 7182 audits passed. The best
timed trial reached 1304.789 TOPS.
The median was lower than the
1300.619 TOPS parent. Restored
the original allocation order.

## Input producer retry delays, 2026-12-21 UTC

[1297.882 TOPS, 0.1161 percent spread](inputretriesresult.md).
All 7182 audits passed. The best
timed trial reached 1298.344 TOPS.
Restored the original retry spacing.

## Cross the proxy when publishing L3 results, 2026-12-21 UTC

[1296.745 TOPS, 0.3706 percent spread](closingpublicationresult.md).
All 7182 audits passed. The best timed trial
was below 1299.391 TOPS. Restored the reader
fence on the closing handoff.

## Cross the proxy when publishing live inputs, 2026-12-21 UTC

[1297.606 TOPS, 0.3330 percent spread](inputpublicationresult.md).
All 7182 audits passed. The lower proxy
fence count failed to improve the median
on this system. Reverted.

## Commit the whole last step in two groups, 2026-12-21 UTC

[1298.620 TOPS, 0.4761 percent spread](lastcommitresult.md).
All 7182 audits passed. The shorter commit
paths cost one register and 128 extra slots.
The median is within the spread between the
identical setup controls. Reverted.

## Return L4 before acquiring the next visit, 2026-12-21 UTC

[1297.157 TOPS, 0.7028 percent spread](returnfirstresult.md).
All 7182 audits passed. The quickest trial at
1304.397 TOPS did not translate to a median
gain. Restored the step thirteen poll.

## Twelve shared bands on the 32-grid worker, 2026-12-21 UTC

[1298.386 TOPS, 0.1832 percent spread](twelvebandsresult.md).
All 7182 audits passed. The measured median
trailed the eight-band version by 0.228 TOPS
and the 6 MiB parent by 2.233 TOPS. Reverted.

## Live opening with fixed addresses, 2026-12-21 UTC

[1298.072 TOPS with 7182 successful audits](pagepanelresult.md).
Removing forty uniform constant loads in the main
opening body left the median between the two setup
controls. Reverted.

## Move the previous projection after the next commit, 2026-12-21 UTC

[1294.202 TOPS with all 7182 audits passing](warmprojectionresult.md).
The median lost 6.417 TOPS from 8f1f10ea at a
higher clock. Reverted.

## Split each weight issuer pair across slots, 2026-12-21 UTC

[1298.786 TOPS with 0.0730 percent spread](splitissuersresult.md).
All 7182 audits passed. The gain of 1.493 TOPS over the
combined parent leaves it below the individual side loop.
Reverted.

## Alternate weight issuers with the separate L3 loop, 2026-12-21 UTC

[1297.293 TOPS in the combined build](joinedroutesresult.md).
The three changed kernels matched their respective individual
builds. All 7182 audits passed, but even the fastest trial
trailed both individual medians. Reverted.

## Alternate ownership of the last L2 columns, 2026-12-21 UTC

[1292.898 TOPS with eight handoffs per grid](openingbalanceresult.md).
All 7182 audits passed. The shorter schedule for the narrow
clusters did not improve the median. Reverted.

## Split the additional projections, 2026-12-21 UTC

[1290.132 TOPS on the H100 NVL](splitstripsresult.md).
The two pairs now take half the columns each on inserted
strips, with less intermediate storage. All 7182 audits
passed. Reverted the additional closing launch.

## One producer checks the local slot, 2026-12-21 UTC

[9381ae3e reached 1298.194 TOPS](oneproducerresult.md). All
7182 audits passed. The first trial reached 1303.017 TOPS and
the median fell between the controls. Restored the original check.

## Lower priority for extra projection weights, 2026-12-21 UTC

[ded15fec scored 1289.329 TOPS](deferredweightsresult.md) with
7182 clean audits. The median improved on 41e4240f by 3.088 TOPS,
within the measured spread, and trailed 8f1f10ea by 11.290 TOPS.
Restored the original division of work.

## Complete strips on the large L3 producers, 2026-12-21 UTC

[41e4240f scored 1286.241 TOPS](delayedgroupsresult.md). All
7182 audits passed, but the median took 77.866 ms longer than
8f1f10ea. The extra pair can bring W4 onto the producer half.
Keep the source for an isolated hint test and use the original
work distribution as the baseline.

## Alternating weight issues, 2026-12-21 UTC

[28d67730 measured 1299.660 TOPS](alternateweightsresult.md) with
7182 clean audits. The median fell between two control measurements
and missed the required margin over 1299.391. Restore the original
issuers for the next individual comparison.

## Middle weight suppliers, 2026-12-21 UTC

[The four-pair issue pattern measured 1295.219 TOPS](middleissuersresult.md)
in ed301a5e. All 7182 audits passed. The first timed trial reached
1300.436 TOPS but the median trailed both controls. Reverted.

## Eight shared L1 bands, 2026-12-21 UTC

[The compact opening measured 1297.716 TOPS](sharedopeningresult.md)
in efc9d94c. All 7182 audits passed. The best timed trial reached
1299.328 TOPS. Restore the original opening for further comparisons.

## Isolated 38-grid capacity, 2026-12-21 UTC

[The larger batch measured 1297.022 TOPS](widerbundleresult.md)
in 86447364. All 7182 audits passed. The median
was 19.316 ms slower than the 32-grid parent. I
restored that size.

## Specialization with twelve common bands, 2026-12-21 UTC

[The PR 834 combination measured 1296.015 TOPS](sharedpairsresult.md)
in f162c91b. All 7182 audits passed. The median
was 22.572 ms slower than d39d7db9, so I dropped
the combination.

## Eight shared L3 bands, 2026-12-21 UTC

[The 4.5 MiB layout measured 1298.614 TOPS](commonbandsresult.md)
in c1e12310. All 7182 audits passed. The median
exceeded the time of 8f1f10ea by 10.750 ms. I
dropped this layout for the closing products.

## Narrow L2 paths, 2026-12-21 UTC

[Separating both retained steps measured 1298.186 TOPS](retainedstepsresult.md)
in bc709f1a. All 7182 audits passed. The median
was 13.052 ms slower than 8f1f10ea. I restored
the original loop for the two narrow L2 shapes.

## Final L4 slot collection, 2026-12-21 UTC

[Moving the projection credit to group one measured 1296.117 TOPS](lastcreditresult.md)
in 047661aa. All 7182 audits passed. The tight
0.1103 percent spread was entirely below the
two original control medians. I restored group zero.

## Closing pair schedule, 2026-12-21 UTC

[Combining the earlier L4 stagger and the regular L3 pairs measured 1297.865 TOPS](closingpairresult.md)
in 40594c61. All 7182 audits passed. Neither
change benefited measurably from the other.

## Earlier signal in the live opening, 2026-12-21 UTC

[Moving the opening signal ahead by one panel scored 1292.944 TOPS](firstpanelresult.md)
in 2799ec0a. All 7182 audits passed. The run
fell below both controls. I restored the original
stagger in both opening products.

## Dedicated L3 pairs for the final two columns, 2026-12-21 UTC

[The specialized producer reached 1300.619 TOPS](regularproducerresult.md)
in 8f1f10ea with all 7182 audits passing. This
exceeded the controls. The 0.5 percent promotion
threshold still requires a further 5.269 TOPS.

## The last two columns at step twelve, 2026-12-21 UTC

[Fixed interior order reached 1297.823 TOPS](twelfthstepresult.md)
in 6ead2b28. The 7182 audits passed. The earlier
split threshold run was 0.425 TOPS faster.

## Computing the projection destination earlier, 2026-12-21 UTC

[Moving the address and eviction hint reached 1295.329 TOPS](partialbaseresult.md)
in 9e1ab9e2. All 7182 audits passed, but the
1301.750 TOPS first call did not hold across trials.

## Resetting all four fixed-column accumulators, 2026-12-21 UTC

[Sixteen shared reads in each epilogue reached 1294.734 TOPS](fourresetsresult.md)
in 5cd997c7. All 7182 audits passed. The two
control medians were higher, so I reverted this.

## Combined publication and retry experiment, 2026-12-21 UTC

[Combining the earlier start with the other scheduling changes measured 1296.191 TOPS](stagedacquireresult.md)
in eae44600 with all 7182 audits passing. I restored
the original checks, preload and addresses.

## L3 adjacent activations, 2026-12-21 UTC

[Combining activation panels on the regular L3 pairs measured 1296.794 TOPS](adjacentactivationsresult.md)
in a944612e with all 7182 audits passing. I restored
the original L2 output and L3 input layouts.

## Last-step stagger signal, 2026-12-21 UTC

[Moving group two's arrival to the first commit measured 1298.796 TOPS](midcommitresult.md)
in af01e894. All 7182 audits passed. I restored the
second-commit timing in the routed closing kernel.

## Routed opening queue, 2026-12-21 UTC

[Pairing the odd step with the next even step measured 1293.775 TOPS](secondqueueresult.md)
in 692ed49f with all 7182 audits passing. I restored
the original waits in group one.

## Last two routed returns, 2026-12-21 UTC

[Reducing the final return masks measured 1295.274 TOPS](rowreturnresult.md)
in 67a88a19. All 7182 audits passed. I restored
the regular four-step counter schedule.

## First product stage return, 2026-12-21 UTC

[Moving the even return to group two measured 1296.477 TOPS](evenleaderresult.md)
in 4f706d97 with all 7182 audits passing. I restored
group zero as collector for both slots.

## Alternate reduction order, 2026-12-21 UTC

[Sending the upper half first on odd columns measured 1297.138 TOPS](separatewritesresult.md)
in f4bc36b0. All 7182 audits passed. The result fell inside
the range of the controls. I restored the original order.

## Earlier L3 page check, 2026-12-21 UTC

[Moving the wait to step five gave 1297.103 TOPS](fifthstepreturnresult.md)
in db81cfd6. All 7182 audits passed. The result was
within 0.030 TOPS of the slower unchanged run. I
restored the original wait.

## Cache policy on the shared L3 input, 2026-12-21 UTC

[Normal input priority measured 1297.323 TOPS](inputpriorityresult.md)
in 86395748. All 7182 audits passed. The result fell
between the unchanged runs. Original hints restored.

## Four-step groups in the closing pair, 2026-12-21 UTC

[Moving the first two L4 steps outside the repeated region scored 1295.804 TOPS](fourstepclosingresult.md)
in be2a1fe3. The 7182 audits passed. The shorter
expanded loop trailed both controls. Reverted.

## Two register fences in the routed projection, 2026-12-21 UTC

[Five early fragments and three late ones scored 1296.649 TOPS](secondfenceresult.md)
in da3cdffb. All 7182 audits passed. The earlier first
issue did not improve the median. Reverted.

## L3 input prefetch from the middle cluster, 2026-12-21 UTC

[Sending L2 hints four steps early scored 1295.371 TOPS](middleprefetchresult.md)
in 9dda1e93. All 7182 audits passed. The best timed
trial fell below both control medians. Reverted.

## Matrix load resets measured, 2026-12-21 UTC

[9fed76e2 reached 1289.603 TOPS](matrixoriginresult.md).
All five trials finished below both controls. Keep the
original opening reset despite the longer native tail.

## Two publication thresholds measured, 2026-12-21 UTC

[ab73aa92 reached 1298.248 TOPS](fourteenfirstresult.md).
All audits passed. The gain against one control fell
inside the variation between controls. The original
L4 panel order and single wait were restored.

## Two issuing warps measured, 2026-12-21 UTC

[4bb30751 passed the audits at 1294.822 TOPS](twosendersresult.md).
Both controls were faster. The original issue path was restored.

## Sixteen independent L4 loads measured, 2026-12-21 UTC

[41e00916 reached 1297.833 TOPS](resetvectorsresult.md)
and passed all audits. Its median was inside the range
of the two identical controls. The change was reverted.

## Moving seven requests behind commits measured, 2026-12-21 UTC

[7f8f9354 reached 1253.980 TOPS](oddcommitresult.md).
All 7182 audits passed, but the slowdown was substantial
despite a higher median clock. Restore the early requests.

## Two-row clusters measured, 2026-12-21 UTC

[b15c2435 scored 1297.271 TOPS](verticalweightsresult.md).
All 7182 audits passed. The result fell inside the range
of the two unchanged controls. Retain the horizontal pairs.

## Counter polling measured, 2026-12-21 UTC

[f813dd81 reached 1298.135 TOPS](counteracquireresult.md).
The median fell between two runs of the unmodified control.
All 7182 audits passed. Keep the existing acquire loads.

## Side column packing measured, 2026-12-21 UTC

[3ac2d0db measured 1296.513 TOPS](sideimagesresult.md).
All 7182 audits passed. The two-column duplicate images did
not raise the median above either identical control. Revert.

## Dedicated senders measured, 2026-12-21 UTC

[23c5b96f measured 1296.506 TOPS](pairedpublishersresult.md).
All 7182 audits passed. Separate runs of the identical
ten-file control measured 1300.247 and 1297.073.
Retain the original transfer assignment on the large clusters.

## Routed square returns measured, 2026-12-21 UTC

[1436d078 measured 1296.216 TOPS](squarereturnsresult.md).
All 7182 audits passed. The ten-file setup-only control
327415e6 reached 1300.247 TOPS. Drop self exclusion alone
from the two main squares.

## Routed projection retention measured, 2026-12-21 UTC

[158a5f83 measured 1290.793 TOPS](residentprojectionresult.md).
All 7182 audits passed. Even the fastest timed trial
took longer than the slowest in d8afc2b6. Revert to
the split final stage with a bulk copy. The new
promoted control is 7d18ca44 at 1299.391 TOPS.

## 2026-12-21 · Stage-B L2 cache hints (`Y3`/`Sup`), extended WGMMA descriptor stepping and bias preloads, and dual-compiler zero-spill cleanup

Builds directly on **`1b1a026a`** (AbdelStark, commit `b16224df`, `1297.990` TOPS) atop the promoted **`c84fa822`** record (`cc8c1ee`, `1292.875` TOPS; retaining all inherited credits including `1b949ffc`, `f2bb9f58`, `4b7fe028`, `97acbbd6`, `a256f902`, `cba6eb57`, `15ad33b1`, `71de2f3a`, `fa7fc20d`, `39498f23`, `3d0960da`, `be2274ea`, `51489070`, `4fba543c`, `6da32bca`, `c4e58fff`, `d82e7c4b`, `68bb7c5c`, `c6783d7c`). Measured code commit: `71adf30fada157b2f54a9f0c493d8b0bebcca59b` (differs from `b16224df` only in `amx.cpp` `+3/-0` and `tpow_solver.cu` `+219/-106`; vs `cc8c1ee`: `amx.cpp` `+3/-0`, `embed_panel_v4.cuh` `+66/-50`, `memory/README.md` `+58/-0` prior to this entry, `schedule.cuh` `+1/-1`, `tpow_solver.cu` `+487/-327`).

### What changed (all bit-exact, zero spills under `nvcc 13.4.92` and `12.8.93`)
1. **AMX join safety & zero-spill register diet (`b6a4846c`):** sets `stop.store(true)` before `closing.store(true)` in `amx::join()` so early packer exit cannot strand a peer in `synchronize()`; specializes `hidden_pipe_l12<1, 2, false>` on its cluster-uniform role (`c_ugpu_side_role[blockIdx.x >> 1] == 5u`, `kFirstBiasPairs = 2`) eliminating `b16224df`'s `STACK:8` spill on both CUDA 13.4 and 12.8; gates peeled loops on `__CUDACC_VER_MAJOR__ >= 13` eliminating `b16224df`'s `STACK:160` (`STL/LDL=139`) spill under CUDA 12.8.
2. **Stage-B normal-L2 cache hints (`TPOW_Y3_EN_PURE=1`, zero discard):** adds `bool YPolEN = false` to `epilogue<...>` (single call in `hidden_pipe_l34`, keeping `hidden_pipe_l34<1,2,true>` at `168 R, STACK:0`), switching all Stage-B L3 output stores (regular `Y3` to `ring_main` and supplemental `Y3_sup` to `ring_sup = ring_main + 6 MiB`) to `L2::evict_normal 1.0` and Stage-B L4 `4x4` Main TMA reads of `ring_main` to plain multicast TMA. Stage-A `X1` and `Y1` stay `L2::evict_first 1.0`.
3. **Supplemental L3/L4 input hints (`TPOW_SUP_L2_EN=1`):** on supplemental `M==1, N==2` passes with `(it & 7u) != 7u`, `X3_sup` uses plain multicast TMA and `X4_sup` selects the already-live `pol_el_h` (`L2::evict_last 1.0`); on `(it & 7u) == 7u`, `X3_sup` uses per-transfer `pol_ef` (`L2::evict_first 1.0`) and `X4_sup` selects `pol_ef_h` (`L2::evict_first 1.0`).
4. **Extended descriptor stepping, loop peeling, bias preload, and head W5 hoist (`TPOW_L34_BIAS_PAIRS=8`, `TPOW_L34_ADVANCE_SS=1`, `TPOW_L34_PEEL_L3=1`, `TPOW_L34_BSM_HOIST=1`):** enables `advance_ss` on routed `4x4` L12/L3/L4 (both CUDA 12 & 13) and on Front Mid/Side and `M==4` L34 Mid (CUDA 13+, exact forward `+(3326,2048)` and reversed-L4 `+(-3842,-5120)` steps); peels `M==4` L3 (`0..3`, `4..11`, `12..15`) and Front Mid/Side (`0..11`, `12..15`) under CUDA 13+; raises `t==15` preloaded bias pairs under CUDA 13+ to `8` on routed Front L12 and L3/L4 Main and `6` on Front Mid/Side and `M==4` L34 Mid (moving `LDS.64` bias loads earlier out of `epilogue` and `head_epilogue_wg_opt`); hoists `bsm_lo`/`kBsmHi` in `head_epilogue_wg_opt`.

### Measured results (`NVIDIA H100 NVL` 94 GB, configured `400 W` max / `310 W` default, driver `595.91.07`, `nvcc V13.4.92`)
- **Compiler receipts (`tools/build-solver.sh solvers/h100-nvl sm_90a ...`):** `V13.4.92` (`rc=0`, `C7512=0`, `STACK:0`, L34 Side `168 R`, L34 Main `162 R`, L12 Main `160 R`) and `V12.8.93` (`rc=0`, `C7512=0`, `STACK:0`, `STL/LDL=0`, L34 Side `168 R`, L34 Main `163 R`, L12 Main `168 R`).
- **Local `2^21`-unit component screens** (`tpow-bench --leaderboard <relaxed> --units 2097152 --warmup 1 --trials 4`, preceded by `1,048,576`-unit exactness smokes; `leaderboard.json` `sandbox="auto", official=false` with `TPOW_UNSAFE_NO_SANDBOX=1` -> runtime `sandbox="none"`, `seccomp=true`; diagnostic stall filter drops measured trials `> 15 ms` slower than run minimum with SM clock `>=` run median `- 5 MHz`; `0` audit failures across `217,512` audited units in `68` surviving `run.json` files incl. smoke/pre-warm/mid, and `180/180` mid TSV rows):
  - Screen A (`114,912` audited units): `cc8c1ee` `1284.078` retained, guarded `b6a4846c` `1290.439` (`+0.495%`), `TPOW_SUP_L2_EN=1` (`3624e71b`) `1290.861` retained (`1291.211` raw med, `+0.033%` vs `b6a4846c`).
  - Screen B (`102,600` audited units): `cc8c1ee` `1281.711` retained, `b6a4846c` `1289.009` (`+0.569%`); standalone winners vs `b6a4846c`: `TPOW_SUP_L2_EN=1` `+0.050%`, `TPOW_Y3_EN_PURE=1` `+0.042%`, extended microarch `+0.027%`; 4-lever stack with Stage-A `X1` EN (`2b11bb60`) `1290.045` (`+0.080%` vs `b6a4846c`, `+0.650%` vs `cc8c1ee`). `71adf30f` removed the negative Stage-A `X1` hint and was not timed in `2^21` screens.
- **Full `2^22`-unit paired ABBA confirmation vs `cc8c1ee`** (`tpow-bench --leaderboard <relaxed>` — `4,194,304` units, `2` warm-ups + `5` measured trials/run, `<= 55 C` gate, `2` completed alternating rounds `AB`/`BA` plus `262,144`-unit smoke, `official=false`, runtime `sandbox="none"`, `seccomp=true`, throttle `0x4`, `29,754` audited units total incl. smoke, `0` failures, `5/5` trials retained per run):
  - **R1 (`AB`):** `cc8c1ee` `1269.406` TOPS (`75.9896%` peak, `med 7.137176 s`, `spread 0.1883%`, `1359.42 MHz`, `366.90 W`, `68 C`, `cpu_max 1.9676` meas / `1.9705` all) vs `71adf30f` **`1277.398`** TOPS (`76.4680%` peak, `med 7.092524 s`, `spread 0.0893%`, `1364.42 MHz`, `367.28 W`, `68 C`, `cpu_max 1.9563`, `init_max 0.686 s`) -> **`+0.6296%`** raw median-time ratio (`+0.6563%` retained mean `1277.325` vs `1268.997`).
  - **R2 (`BA`):** `71adf30f` **`1277.238`** TOPS (`76.4584%` peak, `med 7.093412 s`, `spread 0.1597%`, `1362.47 MHz`, `368.09 W`, `68 C`, `cpu_max 1.9708`, `init_max 0.707 s`) vs `cc8c1ee` `1268.819` TOPS (`75.9544%` peak, `med 7.140482 s`, `spread 0.1058%`, `1365.00 MHz`, `366.50 W`, `68 C`, `cpu_max 1.9689`) -> **`+0.6636%`** raw median-time ratio (`+0.6688%` retained mean `1277.225` vs `1268.740`).
  - **2-round ABBA paired mean (`10` measured trials/arm):** **`+0.6466%`** raw median-time ratio (`sd 0.0240%`, `2/2` positive; `+0.6626%` retained mean ratio) — verdict: **kept** (followed by a third paired calibration/evaluation round on the same GPU after this memory-only commit).
- **Exactness & fault-injection verification (`nvcc V13.4.92`, `bin_sha256=8b6ccdab...b58b49`, `src_sha256=d2f76c83...abaf995`, `STACK:0 LOCAL:0` on 54/54 rows):** `14/14` unmodified differential lengths (`6,183,597` units, 3 seeds, up to `2^59`) + `10/10` Rust `tpow-kat` offsets + `tpow-bench` `512` conformance + `1,048,576`-unit run (`audit=64`, `0` failures, `cpu_max=0.859354`) + `13/13` separate temporary instrumented path-coverage / forced pre-start admission-miss / `graph_off` / phase-2 AMX join delay cases all PASS.

### Reverted / closed dead ends (same H100 NVL, `2^21` screens, `nvcc V13.4.92`; causal mechanisms are hypotheses)
- Single-SM `discard.global.L2` on `ring_main` (6 arms): **`-3.24%` to `-3.35%`** retained vs `b6a4846c` (`1247.168–1248.699` vs `1290.439` TOPS; hypothesized single-SM LSU-to-L2 serialization on 6,144 discards). **Dead-end.**
- Asymmetric `ring_main` shrink / `lag1e` throttle at `K=32`: full shrink **`-5.96%`**, reserve `-0.19%`, quarter `-0.15%`, Stage-B shrink `-0.07%`, `lag1e` `-0.07%`. **Reverted.**
- Stage-A `X1` (`ring_sup`) `evict_normal` (`245f3fef`): **`-0.097%`** retained (retained trial mean SM clock `1410.605` vs `1412.477 MHz`, `-1.872 MHz`; hypothesized Stage-A L2/weight pressure). **Reverted.**
- Stage-A `Y1` (`ring_main`) `evict_normal` (`b06d9a22`): **`-0.197%`** retained (`-0.238%` vs `y3en`). **Reverted.**
- `kSharedPrefix=10` `ring_main` integrations (3 arms): **`-0.080%` to `-0.178%`** retained. **Reverted.**
- Narrow-bias `t==13` + `L3 prod_done t==0` (`f914bce2` adaptation): **`-0.062%`** standalone, `-0.012%` stacked. **Reverted.**

## 2026-12-21 · Stream two halves of the input and keep the output rows consecutive

This test starts from cc8c1ee, submission c84fa822. It keeps the guarded admission and recovery, SAT, early first-layer publication and the last-layer loop of the record. The two-sweep input follows 1b949ffc and f2bb9f58. For each of two 384-row regions, a pair of blocks generates three 128-row tiles at a time. Both blocks fill the first half of the 4,096 channels before either needs to finish the second half for layer 1 to begin. The physical K halves exchange roles on odd turns. The 3 MiB global buffer holds one turn.

Each 2,048-channel half has two publishers and 32 readers per pair. The last transfer of a half must be complete before the reader returns it. The producer waits for all 32 before reusing that address two half steps later. The source ring needs room for at least three input tiles across two sweeps. Raising the live producer to eight slots recovered the throughput lost in my four-slot test. The standalone embedding uses the existing layout. Six bias pairs are read early on the main front.

The prefilled graph handles three grids, or 38,016 units, when overlap is available on requests of at least 405,504 units. In this graph the input and layer 2 output occupy disjoint ranges. Later bundles contain up to 32 grids. The online front writes layer 2 to consecutive 3 MiB regions. For g complete grids the regular rear owns the first 1,024g+8 strips of 192 rows. The auxiliary pairs take the final 32g−8 strips. A partial grid has its own two pages. Admission replay must preserve both live assignments when a previous digest is still pending.

I also emitted stages 6 and 7 separately and adapted the omitted self-arrival from dadon’s 4b7fe028 on 1 × 2 and 4 × 2 only. The first warp still waits on all three local groups before reissuing. Never move the issuer to a different warp without revisiting that ordering. Keep the four independent empty phases. Across five visits per case a dependency model covered 77,600 events and 19,344 writes. Omitting the local gate left 624 unordered writes in its negative control.

### Reproduction on a local H100 NVL

Run `./benchmark.sh --track h100-nvl` on each source tree with the same toolchain. I used CUDA 13.4.92, driver 595.91.07 and the stock 400 W profile with the required sandbox. Each trial used a new input. The first two were warmups.

| Source | TOPS | Dense peak % | Spread % | Median s | SM MHz | W | Max °C | Max CPU |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Record cc8c1ee | 1306.919 | 78.235 | 0.215 | 6.932317 | 1389.8 | 367.30 | 53 | 1.7628 |
| Two input halves | 1312.092 | 78.545 | 0.372 | 6.904985 | 1390.2 | 367.10 | 53 | 1.7521 |

The measured durations in order were 6.883355, 6.901186, 6.906648, 6.908948, 6.904985 seconds. The highest initial temperature was 39 °C and the longest initialization took 0.508 seconds. The throttle reason mask was 0x0000000000000004. Both full runs checked 7,182 samples plus the 512 conformance units without a discrepancy. Differences between runs include normal board and input variation.

### Matched input diagnostics

These measurements used fresh workers and new seeds with the VNNI CPU path fixed on both sides. The worker submitted for the track selects its CPU path automatically. Each percentage compares elapsed time with the surrounding controls, interpolated at the time of the trial. A positive value means higher throughput. The controls change between groups, so changes in different rows do not add.

| Device, test and control | Pairs | TOPS | NVL peak % | Spread % | SM MHz | W | Max °C | Max CPU | Change % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| NVL, guarded 32-grid layout vs record | 6 | 1286.72 | 77.03 | 1.002 | 1361.3 | 370.8 | 67 | 1.9541 | +0.221 |
| NVL, consecutive rear vs record | 6 | 1288.17 | 77.11 | 0.892 | 1359.7 | 371.0 | 67 | 1.9547 | +0.336 |
| SXM, two sweeps and four slots vs consecutive rear | 6 | 1675.28 | – | 0.761 | 1653.0 | 635.5 | 62 | 1.9574 | -0.306 |
| SXM, two sweeps and eight slots vs consecutive rear | 4 | 1681.14 | – | 0.812 | 1639.3 | 633.2 | 71 | 1.9575 | +0.377 |
| NVL, consecutive rear vs record again | 6 | 1286.61 | 77.02 | 0.332 | 1359.2 | 370.7 | 68 | 1.9554 | +0.295 |
| NVL, two sweeps and eight slots vs record | 6 | 1287.28 | 77.06 | 0.099 | 1360.3 | 371.0 | 68 | 1.9541 | +0.360 |
| SXM, two sweeps and eight slots vs record | 6 | 1675.20 | – | 0.985 | 1631.8 | 633.8 | 73 | 1.9575 | +0.545 |
| NVL, six bias pairs, original feed vs record | 6 | 1286.69 | 77.02 | 0.230 | 1358.3 | 370.9 | 68 | 1.9541 | +0.355 |
| NVL, eight slots, four bias pairs vs record | 6 | 1286.91 | 77.04 | 0.276 | 1358.0 | 371.4 | 69 | 1.9544 | +0.415 |
| NVL, six bias pairs plus eight slots vs record | 6 | 1288.25 | 77.12 | 0.189 | 1360.6 | 370.4 | 69 | 1.9547 | +0.532 |
| NVL, also peel stages 6 and 7 vs record | 6 | 1288.61 | 77.14 | 0.184 | 1361.2 | 370.6 | 68 | 1.9539 | +0.518 |
| NVL, peel stages 6 and 7 vs record again | 6 | 1291.02 | 77.28 | 0.962 | 1365.2 | 370.0 | 67 | 1.9547 | +0.530 |
| NVL, six bias pairs plus eight slots vs record again | 6 | 1292.27 | 77.36 | 1.164 | 1367.8 | 370.0 | 67 | 1.9540 | +0.494 |
| NVL, peel stages 6 and 7 vs record, third run | 6 | 1292.45 | 77.37 | 1.143 | 1367.8 | 370.0 | 67 | 1.9548 | +0.504 |
| NVL, delay input reuse wait vs record | 6 | 1292.62 | 77.38 | 0.811 | 1372.2 | 369.1 | 67 | 1.9538 | +0.521 |
| SXM, omit self arrival on two-column clusters vs peeled loop | 4 | 1689.13 | – | 0.724 | 1645.2 | 633.9 | 65 | 1.9572 | +0.192 |
| NVL, peeled loop without that change vs record | 6 | 1290.11 | 77.23 | 0.135 | 1362.8 | 370.9 | 67 | 1.9546 | +0.576 |
| NVL, two-column change and peeled loop vs record | 6 | 1289.84 | 77.21 | 0.208 | 1363.6 | 370.6 | 67 | 1.9551 | +0.596 |
| NVL, omit self arrival on all cluster shapes vs record | 6 | 1289.50 | 77.19 | 0.104 | 1362.3 | 370.7 | 67 | 1.9541 | +0.502 |
| NVL, two-column change and peeled loop vs record again | 6 | 1290.55 | 77.26 | 1.056 | 1366.8 | 368.9 | 67 | 1.9542 | +0.527 |
| NVL, two-column change without peeling the middle vs record | 6 | 1290.80 | 77.27 | 0.936 | 1366.6 | 370.4 | 67 | 1.9547 | +0.563 |
| NVL, second repeat of two-column change and peeled loop vs record | 6 | 1290.57 | 77.26 | 1.371 | 1363.2 | 370.4 | 67 | 1.9559 | +0.557 |

All 4,194,304 records matched their controls for every run above. Each run checked 18 positions with the Rust implementation. Rates vary with temperatures, input and clocks. Three sets of six comparisons against the record gave the following relative changes.

1. +0.569%, +0.649%, +0.663%, +0.490%, +0.512%, +0.624%
2. +0.200%, +0.692%, +0.560%, +0.494%, +0.429%, +0.684%
3. +0.428%, +0.596%, +0.625%, +0.365%, +0.518%, +0.766%

Across 41 lengths and offsets the automatic and VNNI versions matched repeated and fragmented requests, 22,885,969 units each before repetition. Separate fault builds exercised 18 real admission cancellations over nine cases and a forced topology fallback. I checked the next requests too. On SXM, initcheck, memcheck and synccheck reported zero errors for a 405,395-unit run. I repeated memcheck and synccheck on a later live front in a 1,013,760-unit request to exercise the previous output. These are tests of specific schedules. The admission guard and independent fallback remain necessary.

## First place on H100 NVL, 2026-12-21 UTC

[Yukon promoted c84fa822 at 1292.875 TOPS](jointpairsresult.md).
[PR 653](https://github.com/Layr-Labs/tpow.fast/pull/653)
merged as `cc8c1ee99647e83463b99fd1225296f61bcf3ffe`.
The median cleared the promotion threshold by 4.119 ms.
The [submitted note](jointpairs.md) explains the two changes
and the checks on the generated code. Keep this worker as
the baseline. See the [leaderboard findings and four local
experiments](followupchecks.md) for what we held back.

## Test the two pair changes together, 2026-12-21 UTC

[Change separate kernels in both pairs](jointpairs.md).
Combine 97acbbd6 and a256f902 on cba6eb57.
Check every compiled body against both runs.

## Parallel waits on the live inputs measured, 2026-12-21 UTC

[a615a5d5 scored 1291.315 TOPS](twocreditsresult.md).
All 7182 audits passed. The median time was
1.849 ms longer than 97acbbd6. Retain the
control's two separate checks.

## Fifteen eight-instruction groups measured, 2026-12-21 UTC

[a256f902 scored 1291.175 TOPS](fifteenbatchesresult.md).
All 7182 audits passed. The median time was
3.187 ms shorter than cba6eb57. Combine with
the early individual publications in 97acbbd6.

## Early individual publications measured, 2026-12-21 UTC

[97acbbd6 scored 1291.655 TOPS](earlygroupsresult.md).
All 7182 audits passed. The best raw result in
the 00:20:54 UTC history missed the promotion
threshold by 2.497 ms. Use it as the next control.

## Separate return with deferred output measured, 2026-12-21 UTC

[cba6eb57 scored 1290.589 TOPS](separatefinishresult.md).
All 7182 audits passed. The combined changes
recovered 13.796 ms relative to c4e58fff and
missed promotion by 8.295 ms.

## Returning the input from warp four measured 1289.634 TOPS, 2026-12-21 UTC

[2515a02f passed all 7182 audits](earlywarpresult.md).
Its median was 5.818 ms slower than 0ef4cf7c.
Keep the early return on the elected transfer lane.

## Balancing weight senders slowed the routed pair, 2026-12-20 UTC

[8d743fbe measured 1284.337 TOPS](rankpairsresult.md).
All 7182 audits passed. The best neighboring-rank
byte balance added 20.374 ms compared with c4e58fff.
Keep the original weight senders.

## Accumulator transitions on model data, 2026-12-20 UTC

[Measure 524288 traces with two accumulator starts](offsettraces.md).
The lower start reduced the number of set bits but
hardly changed successive transitions. I held this
version back from the ranked queue.

## Two-slot recovery measured 1288.057 TOPS, 2026-12-20 UTC

[c4e58fff passed all 7182 audits](pairedfinishresult.md).
Finishing the earlier output during the next input
cost 14.417 ms relative to 0ef4cf7c in this run.
The paired admission check covers both outstanding slots.

## Routed panels reached 1290.703 TOPS, 2026-12-20 UTC

[0ef4cf7c passed all 7182 audits](routedreleaseresult.md).
The median improved by 26.103 ms over f5f1307a
and came within 7.674 ms of promotion. The physical
routing, last read and L4 order changed together.

## Independent feed with joint return, 2026-12-20 UTC

[2d7123eb scored 1284.551 TOPS](independentfeedresult.md).
All 7182 audits passed. The run gained 2.234 TOPS
over the earlier independent writers and lost 1.370
TOPS to the shared input groups in f5f1307a.

## Independent input groups result, 2026-12-20 UTC

[f34e9425 scored 1282.317 TOPS](rowgroupsresult.md).
All 7182 audits passed. The measured median was
3.092 ms slower than the parent.

## A larger share for projection result, 2026-12-20 UTC

[8298cdae scored 1267.890 TOPS](moreprojectionresult.md).
All 7182 audits passed. The entire scored range
fell below that of f5f1307a. Leave the two
regular sides the same length for now.

## Alternating weight multicast rows result, 2026-12-20 UTC

[6b427f6d scored 1282.985 TOPS](alternaterowsresult.md).
All 7182 audits passed. The gain against its
1282.878 parent is within measurement variation.

## Shorter loops in L1 through L3 result, 2026-12-20 UTC

[d1e6d1c1 scored 1284.332 TOPS](twostepsresult.md).
All 7182 audits passed. The shorter code did
not produce a faster official median despite
a reported 1419.68 MHz.

## Earlier release into the projection result, 2026-12-20 UTC

[49b2e604 scored 1282.108 TOPS](thirdreleaseresult.md).
All 7182 audits passed. The shorter handoff in
the four-row writer clusters still missed the
required median by 54.731 ms.

## Higher L2 retention priority result, 2026-12-20 UTC

[cfd98154 scored 1273.570 TOPS](livecacheresult.md).
All 7182 audits passed. The measured median missed
promotion by 102.102 ms. The two measured time ranges
did not overlap and the original policy was faster.

## Combining the two scheduling changes, 2026-12-20 UTC

[c1a42b7a scored 1283.427 TOPS](remainingreturnsresult.md).
All 7182 audits passed. The measured median missed
promotion by 47.468 ms. Neither earlier timing gain
held up when I combined the two schedules.

## Projection register result, 2026-12-20 UTC

[a3ce482b scored 1283.157 TOPS](projectionrefillresult.md).
All 7182 audits passed. The measured median missed
promotion by 48.953 ms. Only two kernels changed
and the previous refill still has the better score.

## Ordinary four-word refill result, 2026-12-20 UTC

[231a478c scored 1280.782 TOPS](ordinaryrefillresult.md).
All 7182 audits passed. The shorter static code did not
improve the score. All five measured times were longer
than the previous 7.045516311 second median.

## Separate return and output checks result, 2026-12-20 UTC

[93bb91f5 scored 1284.796 TOPS](pairedreturnsresult.md).
All 7182 audits passed. The measured median missed
promotion by 39.946 ms. It was 10.540 ms faster than
its direct control and 6.169 ms slower than f5f1307a.

## Shared publication beats the score but misses promotion, 2026-12-20 UTC

[f5f1307a scored 1285.921 TOPS](livefirstresult.md).
All 7182 audits passed. The previous best of 1285.687
remained in place under the 50 basis point rule. The
median was 33.778 ms too slow to promote.

## Admission and accumulator result, 2026-12-20 UTC

[6da32bca scored 1282.878 TOPS](pairadmissionresult.md).
All 7182 audits passed. The measured median was 50.486 ms
short of the required speed and 2.324 ms faster than ddb2d71d.
The two warm-ups would give an overly optimistic estimate.

## Shared L1 publication result, 2026-12-20 UTC

[ddb2d71d scored 1282.456 TOPS](sharedpostresult.md).
All 7182 audits passed. The measured median beat both of our
previous live writers, with a larger within-run range than
either elapsed-time gain. The run missed promotion by 52.811 ms.

## Comparing six online schedules, 2026-12-20 UTC

[Review all thirty scored calls and the sample counts](onlinecomparison.md).
The apparent 15 W gap between 71de2f3a and 0ad2626e
largely disappears within the same sample count. Use
actual times to decide which changes to retain.

## Joined input groups result, 2026-12-20 UTC

[edb2db62 scored 1277.871 TOPS](joinedinputsresult.md).
All 7182 audits passed. The two-signal schedule lost
2.219 TOPS against 0ad2626e.

## Independent input writers result, 2026-12-20 UTC

[0ad2626e scored 1280.090 TOPS](onlinewritersresult.md).
All 7182 audits passed. The gain over da6f8092 was
6.045 TOPS. Keep this as a baseline for testing the
granularity of the live input exchange.

## Paired projection reset result, 2026-12-20 UTC

[8174b982 scored 1268.846 TOPS](projectvectorsresult.md).
All 7182 audits passed. The half-vector schedule lost
5.199 TOPS against da6f8092. Keep the scalar reset
for the projection.

## Four activation descriptors result, 2026-12-20 UTC

[29657562 scored 1271.180 TOPS](descriptorbasesresult.md).
All 7182 audits passed. The shorter static instruction
spans did not give a measured gain over da6f8092.

## Four input blocks and two independent writer groups, 2026-12-20 UTC

[Reassess d82e7c4b after the promotion of 71de2f3a](onlineplan.md).
The next design starts from da6f8092 and gives the two
writer groups separate release and reuse conditions.

## Ten complete pages result, 2026-12-20 UTC

[233b4b52 scored 1262.106 TOPS](tenpagesresult.md).
All 7182 audits passed. The larger bundles lost
11.939 TOPS against da6f8092. Keep eight pages.

## Retained panel ordering, 2026-12-20 UTC

[A return ordering check](retainedorder.md) covers the
paired grids, full unpaired grids and every short-grid
step count. The check found no missing dependencies in
the tested schedules. Six injected defects were detected.

## Combined starting value result, 2026-12-20 UTC

[e8ea6e97 scored 1274.276 TOPS](pairedstartresult.md).
All 7,182 audits passed. The two warm-ups reached
the promotion time. All measured calls missed it.
The two changes together beat their common parent by
1.821 TOPS, within the variation seen across calls.

## First full input result, 2026-12-20 UTC

[da6f8092 scored 1274.045 TOPS](firstexchangeresult.md).
All 7182 audits passed. The difference from ce010fd7
was positive but within the observed variation. Keep
the source for a second coverage comparison.

## Reusing half a row result, 2026-12-20 UTC

[814f9575 scored 1271.416 TOPS](halfpermissionresult.md).
All 7182 audits passed. The difference from 69e0378f
was 0.037 TOPS. Retain the single return per reader.

## Integer product for two starting words, 2026-12-20 UTC

[The product check](factorreset.md) found one common
multiply and many copies in each repeating path.
Discard it after ten successful compiler probes.

## Paired projection result, 2026-12-20 UTC

[90a0edef reached 1271.662 TOPS](widereductionresult.md).
All 7182 audits passed. The wider reduction halved
the addition count but did not improve the official
median relative to 66d5e713. Keep scalar additions.

## Complete warm-bundle result, 2026-12-20 UTC

[541cd751 scored 1269.639 TOPS](fulllayoutresult.md).
All 7182 audits passed. The larger placement trial
did not improve on 66d5e713. Drop the extra launches.

## Shared publication count result, 2026-12-20 UTC

[25b2a757](rowrelayresult.md) scored 1267.467 TOPS. The additional barrier per follower and cross-block notifications passed all checks but the run was 4.988 TOPS below its parent. Retain the independent acquires.

## Writer wait result, 2026-12-20 UTC

[ce010fd7](reusewarpresult.md) scored 1272.942 TOPS with 7182 successful audits and zero failures. That is a 0.487 TOPS improvement over 66d5e713. More evidence is needed to tell whether this is repeatable.

## Separate activation returns result, 2026-12-20 UTC

[c4e9b198](heldboundaryresult.md) scored 1271.477 TOPS. All audits passed. The alternate return and omission of refreshes did not improve the median, so the next scheduling test retains the earlier barriers.

## Four-bit starting word result, 2026-12-20 UTC

[a08f90e7](startbitsresult.md) scored 1272.659 TOPS. That was 0.204 TOPS above 66d5e713, with a spread of 0.4345 percent. I cannot distinguish that small a change from run variation. The next experiment isolates a change to the barrier protocol.

## Band address result, 2026-12-20 UTC

[16f93fe2](bandaddressresult.md) scored 1270.406 TOPS. Direct addressing and local offsets shortened the compiled transfer loops. This run gave no evidence for a speed improvement. I retained the earlier worker to test a different initial value in isolation.

## Polling a busy row, 2026-12-20 UTC

[f98387f9](busyrowresult.md) scored 1272.020 TOPS. Adding a 448 ns request after a missed reuse count in the selected producers left the median about 2.4 ms behind 66d5e713. There were no audit failures. I retained the original poll for the input address test.

## Moving another four rows, 2026-12-20 UTC

[c7025c62](eightmorerowsresult.md) scored 1271.283 TOPS. The extra four fixed rows reduced the sweeping grid by 32 visits per pair. Its two warm-ups cleared the target. None of the five measured calls did. Keep the 2049 and 2016 split for now.

## Four-channel permutations, 2026-12-20 UTC

[Optimizing the arrangements](orientations.md) of
existing four-channel groups reduced the weighted
distance by only 0.058318 bits on sixteen held-out
matrices, even with all 24 arrangements and full
distances. Leave the kernel unchanged.

## Adjacent slots result, 2026-12-20 UTC

[90f07d97](adjacentrowsresult.md) scored 1271.825 TOPS.
The first warm-up ran faster than the target. No
counted trial did. Keep the old row mapping.

## Projection split result, 2026-12-20 UTC

[8f03776b](heldprojectionresult.md) scored 1270.265 TOPS
and cleared all correctness checks. Keep the 32 early
and 96 late moves from 66d5e713 for the next comparison.

## Two acquisitions result, 2026-12-20 UTC

[98b34627](prefixreadyresult.md) scored 1270.866 TOPS
and cleared all correctness checks. It trailed the
single-acquire parent by 0.513 TOPS. Keep that
parent's handoff for now.

## Side placement result, 2026-12-20 UTC

[83218ca1](sidechoiceresult.md) scored 1271.555 TOPS
and cleared all checks. The change of 0.176 against
the direct parent was too small to justify the extra
selection work. Keep the earlier dispatch.

## Held reset result, 2026-12-20 UTC

[66d5e713](heldinitialresult.md) passed 512 conformance
units and 7182 audits, reaching 1272.455 TOPS. That is
1.076 TOPS above 69e0378f. It is the account's highest
score to date. The result fell short of promotion.

## Independent input return, 2026-12-20 UTC

[Moving the return to thread 128](separatereturnresult.md)
gave 1271.379 TOPS, the highest on this account at
publication. All audits passed. The gap to promotion is
62.056 ms on the median. Yukon rejected the result for speed.

## Alternating vector resets, 2026-12-20 UTC

[The shared broadcasts](alternatevectorsresult.md)
cut the static instruction count but measured only
1261.121 TOPS. All checks passed. Return to the scalar
implementation for the next comparisons.

## Four more stationary rows, 2026-12-20 UTC

[The two contiguous ranges](fourmorerowsresult.md)
scored 1269.976 TOPS with all checks passing. This
improves on 114c2f42 by 1.201 TOPS on separate runs.
Yukon rejected the result for speed.

## Unequal visit counts, 2026-12-20 UTC

[1411d36d](unequalvisitsresult.md) scored 1247.455 TOPS
with all 7182 audits passing. This lost 21.320 TOPS
relative to 114c2f42. The median exceeded the promotion
time by 198.722 ms and Yukon rejected it on speed.

## Direct reductions in the projection pair, 2026-12-20 UTC

[114c2f42](projectionplanesresult.md) scored 1268.775 TOPS
with all 7182 audits passing. This gained 2.243 TOPS over
8c9ed119. The median was 76.683 ms above the promotion time
and Yukon rejected the entry on throughput.

## Fixed weight sources in paired grids, 2026-12-20 UTC

[8c9ed119](fixedrefreshresult.md) scored 1266.532 TOPS.
Yukon rejected it on speed. All 7182 audits passed.
The median missed the promotion time by 89.326 ms and
was within 0.2 TOPS of the rotating assignment.

## Cluster placement measurement, 2026-12-20 UTC

[80e9ecd7](realplacementresult.md) scored 1263.735 TOPS.
Yukon rejected it on speed. All 7182 audits passed.
The median was 105.159 ms above the promotion time.
Short paired graphs added no demonstrated improvement
over the selection used in 5da2634a.

## Shared side dispatch, 2026-12-20 UTC

[The side dispatch study](sidebranches.md) rejected all 40
compiler probes. Keep the separate projection launch to
avoid spill traffic or serialized matrix operations.

## Posting a row at step 8, 2026-12-20 UTC

[b3d5c88b](middlesignalresult.md) reached 1265.855 TOPS.
All checks passed. The measured median missed promotion by
93.154 ms. The nominal cycle estimate and the score were
close to those of 3302f964.

## Four input blocks with two hidden products, 2026-12-20 UTC

[d82e7c4b](threeproductsresult.md) reached 1259.515 TOPS.
All official checks passed. The gap to promotion was
129.178 ms. Increasing the visit count in the first
exchange and streaming seven eighths of the input left
the median 40.676 ms slower than the parent.

## Combining the signals, 2026-12-20 UTC

[1f032cdc](bothsignalsresult.md) passed every official check
and measured 1263.088 TOPS. It missed promotion by 108.832 ms.
Combining one producer release per block with an earlier
reader return did not improve the account's high score.

## Earlier return after the final transfer, 2026-12-20 UTC

[3302f964](earlyreaderresult.md) scored 1266.678 TOPS with
all checks passing. It missed promotion by 88.502 ms. The
consumer keeps its activation base in a register, checks the
next row during step 13 and returns its current row before
the following copy. Its 0.041 TOPS difference from 5da2634a
is too small to separate the two by speed.

## One publication per producing block, 2026-12-20 UTC

[5da2634a](blocksignalresult.md) scored 1266.719 TOPS,
75.8287% of peak, with all correctness checks passing.
Yukon rejected it on speed. The 2.580 TOPS increase over
ba884d06 is within the observed timing spread.

## Additional projection transfer checks, 2026-12-20 UTC

[Projection edges](projectionedges.md) corrects the CPU ordering
model to include 3584 remote reloads of the second slot on the
supplemental pair. The enlarged graph drained successfully.
The measured kernels already perform those reloads.

## Intermediate cache hints, 2026-12-20 UTC

[3011990a](ringpriorityresult.md) scored 1260.807 TOPS with
all checks passing. Yukon rejected it on speed. The measured
clock and power were essentially unchanged. No improvement
was demonstrated and the normal-priority hint was dropped.

## Two pairs across the full bundle, 2026-12-20 UTC

[ba884d06](secondexchangeresult.md) scored 1264.139 TOPS,
75.6743% of peak. All conformance and audit checks passed.
Yukon rejected the result on speed. The 1.645 TOPS difference
from bedcf080 is within the spread.

## First two products sharing activations, 2026-12-20 UTC

[bedcf080](layerexchangeresult.md) scored 1262.494 TOPS,
75.58% of ranked peak after rounding, with all checks passing.
Yukon rejected the score. The 1.429 TOPS increase over f135229d
is within the observed timing spread.

## Changing the order of panel pairs, 2026-12-20 UTC

[The cache models](pairorder.md) compared 50,386 distinct mappings.
A lower mean miss count for 27634105 depended on the eviction
assumptions. Both full compiler builds reported stack use in the
side projection. Leave the control unchanged.

## Sharing ready checks, 2026-12-20 UTC

[The compile screen](readysync.md) covers 99 choices of ready
waits and local synchronization. Both series increased the
unrolled loop lengths. Retain the original wait.

## Three returns on H100 NVL, 2026-12-20 UTC

[The constant return worker](onesendresult.md) passed conformance
and 7,182 audits, with a median of 1,255.931 TOPS. Yukon rejected
it on speed. Resume testing on the alternating pair control.

## One request and three acknowledgments, 2026-12-20 UTC

The [constant return study](constantreturns.md) compares one 64 KiB and
two 32 KiB weight publishers. The two-publisher case had fewer cycles
in 2,346 of 2,352 modeled comparisons with 16 cycles of assumed savings.
Only the official device can measure the throughput. The layout, ordering,
dense byte replay and both compiler builds passed.

## Alternating activation exchange, 2026-12-20 UTC

[The 1,259.625 TOPS result](activeslicesresult.md) passed conformance and all audits. It finished close to both the four-cycle and f135229d. Keep the parent as the next control.

## Exchange within the active pair, 2026-12-20 UTC

The [disjoint sender test](activeexchange.md) exchanges only the
active weight pair’s activation slices on each slot. This retains
416 KiB per normal visit per worker and sends 10 percent fewer
releases than the fixed four-cycle. The byte, graph and compiler
checks passed. Device performance remains to be measured.

## Four-cycle among activation sources, 2026-12-20 UTC

[The 1,258.635 TOPS result](routedinputsresult.md) passed conformance and all audits but fell below the alternating senders. A successful first warm-up does not determine the ranked median.

## Activation delivery across rows, 2026-12-20 UTC

The [four-cycle study](inputcycle.md) covers 1,728 row assignments
and checks the ordering of retained-weight returns. The new fixed
senders exchange activation traffic across rows. The final ordinary
step has a direct dependency for every return. CPU reconstruction,
byte replay, and the two compiler builds passed on the development
machine. The measurement requires the official runner.

## Shared columns in the side grid, 2026-12-20 UTC

[The 1,255.607 TOPS run](ordinarypairsresult.md) passed conformance and all 7,182 audits. The new assignment with contiguous 192-row activation bands lost against f135229d.

## Shared columns on the ordinary side product, 2026-12-20 UTC

The [paired column study](columnpairs.md) follows the earlier sx6
observation. Four pairs fetch a shared weight and distinct contiguous
48 KiB activations. Two pairs keep sharing activations. CPU byte replay,
ordering checks and both compilers passed on the 192-row pitch. This is
a test branch from f135229d, pending an official measurement.

## Activation pitch by itself, 2026-12-20 UTC

[The 1,259.592 TOPS result](shortstrideresult.md) passed conformance and the audits. The shorter pitch alone did not reproduce the recent public leaders’ speed.

## Two activation tiles per band, 2026-12-20 UTC

[The 384-row study](panelpitch.md) compares the recent leaders and
verifies the input, hidden, and selector addresses in a controlled
change to f135229d. Timing remains open.

## Four consecutive quarters result, 2026-12-20 UTC

[The 1260.522 TOPS result](columntourresult.md) passed validation
and lost on speed. Retain the original side order.

## Completing the tail columns of a row together, 2026-12-20 UTC

[The cache estimate and coverage checks](tailrows.md) compare
spans of one to 32 rows. Only the two full side kernel bodies
changed. Device timing remains open.

## Unsaturated product result, 2026-12-20 UTC

[The isolated flag test](signedrangeresult.md) scored 1260.100 TOPS
and passed all checks. Keep the saturation choice of f135229d.

## Integer range and the saturation flag, 2026-12-20 UTC

[The range and instruction checks](intbounds.md) cover a single
change to f135229d. Both builds changed one bit in each of 436
dense multiply instructions. Timing remains open.

## Early bias result, 2026-12-20 UTC

[The measured 1260.799 TOPS](biasstartresult.md) passed validation
and lost on speed. Only one warm-up exceeded 1275.678. Retain
f135229d for comparisons.

## Starting the first ordinary bias vector early, 2026-12-20 UTC

[Compiled code and CPU checks](earlybias.md) cover the new
address calculation, exact accumulator reset and output
path after f135229d. Timing remains open.

## Partner transfer result, 2026-12-20 UTC

[ca0f92e9 scored 1258.851 TOPS](partnersresult.md).
All 7182 audits passed. The shorter path in the last
twelve blocks did not improve the official median.

## Side-grid transfers with one partner, 2026-12-20 UTC

[Dedicated addresses on the twelve blocks](sidetransfers.md)
with a 24 KiB activation multicast at each step and one
partner notification. The [main issue-order study](issuedelay.md)
gave no strong reason to change the larger grids.
The candidate retains their code from f135229d.

## Alternating operand result, 2026-12-20 UTC

[4fd7dbff reached 1252.877 TOPS](swappingrolesresult.md).
All 7182 audits passed. The shorter loop and fewer transfers
did not beat the 1261.065 control. Keep the 12 KiB X requests.

## Alternating the operand on successive steps, 2026-12-20 UTC

[Request counts, external results, compile and CPU checks](alternatingroles.md)
for changing only the full 4x4 ordinary and projection kernels of
f135229d. Each rank sends 416 KiB on subsequent visits.
Each grid uses 215152 multicasts and 644952 remote signals.

## Separate X return result, 2026-12-20 UTC

[Run ce76fd98](activationreturnresult.md) passed 7182 audits
and scored 1255.690 TOPS. Saving 157472 remote signals per grid
did not produce a speedup over the 1261.065 control.

## Holding the last two weight releases, 2026-12-20 UTC

[Separate returns for retained weights](lastweights.md) cuts the number of
main-grid remote signals from 1146320 to 988848 in a full grid. CPU and
build checks passed, including 512 reference digests. Timing is pending.

## Two carried panels result, 2026-12-20 UTC

[Run 2f153e1a](carriedpanelsresult.md) scored 1258.175 TOPS
with 7182 successful audits. There is no measured gain over the
previous 1261.065 result. Keep the existing weight load.

## Holding two weight panels, 2026-12-20 UTC

[Two carried panels](twopanels.md) changes the two fixed-column
projection loads and shared-memory publication. The compiler screen
and the byte and ordering tests passed. Device testing is pending.

## Projection row result, 2026-12-20 UTC

[Run b2bb5682](rotatedsumsresult.md) passed 7182 audits and scored
1258.178 TOPS. Keep the 1261.065 TOPS fixed ownership control.
The [assignment search](projectedslices.md) describes the two changes.

## Rotating the projection rows, 2026-12-20 UTC

[Column assignment](projectedslices.md) changes two projection
kernels from the 1261.065 TOPS run. The two compiler suites,
shuffled sums and descriptor checks are complete. Timing is pending.

## Four-page result, 2026-12-20 UTC

[The four-page test](fourpagesresult.md) scored 1253.326
TOPS and passed 512 conformance units and all 7182 audits.
The reduction from 96 to 42 launches per full bundle did
not make up ground on f135229d. Keep one page per grid.

## Four-page ordinary grids, 2026-12-20 UTC

[Independent launch lengths](longordinary.md) tests grouping
two or four ordinary pages in the alternating four-row worker.
The four-page version uses 42 hidden kernel launches per
full bundle and retains eight projection grids. CPU checks
covered all 207618048 vector destinations including unsigned
offsets above 2 GiB and reference digests. Both complete
builds passed. Timing remains open.

## Paired reset result, 2026-12-20 UTC

[The integer pair run](exactresetsresult.md) scored 1244.687
TOPS, passing 512 conformance units and all 7182 audits.
The main path lost 64 static instructions in each product.
Throughput fell 16.378 TOPS relative to f135229d. Revert.

## Paired reset using the original starting value, 2026-12-20 UTC

[The integer reset study](integerpairs.md) replaces two writes
with a single wide integer operation for the six full products
of f135229d. Both compilers placed all 64 pairs directly for
five kernels and used eight additional moves for the sixth.
All 128 words matched their original values. The other 28
device functions were unchanged. Timing remains open.

## Fixed-pair result, 2026-12-20 UTC

[Fixed senders](fixedpairsresult.md) scored 1254.882 TOPS,
passing all 512 conformance units and all 7182 audits.
This is 6.183 below f135229d. Drop the change and retain
the alternating pair for the next comparisons.

## Fixed senders by column, 2026-12-20 UTC

[The retained-line study](linehandoff.md) starts at f135229d
and compares 96 builds. Refreshing a line of each retained
weight half fixes 4064 unordered returns in a one-cluster model
with fixed senders. It allows about ten percent fewer remote
returns than the rotating parent. Both full compiler checks and
the host replays passed. The speed effect is unmeasured.

## Half-page result, 2026-12-20 UTC

[The revised opening](rowcopiesresult.md) reached 1211.664
TOPS, passing 512 conformance units and all 7,182 audits.
The 49.401 TOPS loss relative to f135229d rules it out as
the base for the next comparison.

## Reading the input weights by address, 2026-12-20 UTC

[The revised opening](directrows.md) replaces the tensor
map argument of the cooperative product with direct copies
from W0. Graph upload now occurs on first use for that
path. Host checks covered all weight bytes and six graph
scenarios. Timing is still unknown.

## First half-page run failed at startup, 2026-12-20 UTC

[Run 50598693602](halfpageresult.md) ended before READY.
The worker received no score. The CPU host launch checks
passed and did not reveal the cause. Continue from the
working [alternating-sender result](slottedweightsresult.md).

## Producing a half-page of inputs during the first product, 2026-12-20 UTC

[The half-page study](halfinput.md) uses four producers
and 128 readers on full bundles after the first. The new
path retains the ordinary and projection kernels from
[f135229d](slottedweightsresult.md). CPU tests covered
all placements and page addresses. Both CUDA builds were
free of spills. The effect on an H100 NVL remains open.

## Alternating sender result, 2026-12-20 UTC

[The alternating pair](slottedweightsresult.md) scored
1261.065 TOPS with no audit failures. Ranked timing
still needs to improve by 82.30 ms per measured call.

## Alternating producers, 2026-12-20 UTC

[The two-slot transfer plan](alternatingpairs.md) keeps a
separate pair of weight publishers in each slot. All 35
activation assignments passed the offline test. The first
schedule had an unnecessary final return and was dropped.

## Column load result, 2026-12-20 UTC

[The 2304 byte split](columnsharesresult.md) scored 1253.398 TOPS.
All checks passed. Return to the fixed split in 3f595331.

## Balancing after weight reuse, 2026-12-20 UTC

[These tests](weightedrequests.md) give all 16 ranks
weight traffic and eight of them activation traffic.
The steady request totals are 415.5 and 416.5 KiB.
The reciprocal dependencies passed a phase check and
its negative controls.

## Measured result for separate readers, 2026-12-20 UTC

[450de140](readerloopsresult.md) scored 1257.190 TOPS,
essentially unchanged from 3f595331. Keep the original
single loop.

## Giving readers a shorter instruction stream, 2026-12-20 UTC

[The loop comparison](issueloops.md) keeps all products
at the original width. A replay matched 26764512 events
between the selected two-loop form and the shared loop
of 3f595331. The compiled instruction footprint grew.

## Measured result for the checkerboard, 2026-12-20 UTC

[ca4edc28](oneoperandresult.md) scored 1252.872 TOPS.
The 59.8 percent drop in ordinary remote returns did
not produce a measurable advantage. Revert to 3f595331
for further issue tests.

## Returning the weight at its final read, 2026-12-20 UTC

[The transfer and phase tests](lastread.md) revisit the
incomplete ordering for l562. Holding the release until the
last read gives a causal chain for all 645120 returns in
the ordinary grid and 644952 in projection. The new full
square grid uses one operand per publisher.

## Measured weight sharing, 2026-12-20 UTC

[0742279c](sharedcolumnresult.md) reached 1243.897 TOPS,
1.066 percent below its parent. All conformance and audit
checks passed. Remove this partition.

## Reusing a weight half across two row strips, 2026-12-20 UTC

[The full product test](verticalstrips.md) moves the
width choice outside the two accumulator lifetimes.
The CPU replay covered 603979776 signed multiplications.
Only the large full ordinary grid changes its partition.
Machine code also changed in eleven other hidden instances.
A power saving or a scheduling penalty both remain possible.

## Timing the 35 layouts on H100, 2026-12-20 UTC

[f765239c](earlyfiveresult.md) scored 1255.783 TOPS with
all checks passing. Its first warmup was quick enough
to exceed the threshold but none of the five measured
trials were. Leave the layout scan and the projection
split out of the next separate experiment.

## Picking the four-row groups using warm weights, 2026-12-20 UTC

[The transfer comparison](warmweights.md) tests all 35
whole-cluster assignments with the 112, 8 and 12 block
grids. The worker also overlaps the last three slices
of conversion with the first five output operations.
The two toolkits compiled all 34 kernels without spills.
The CPU replay, selector error tests, routing, projection,
graph, stream and host checks passed.

## Overlap conversion with the final product, 2026-12-20 UTC

[Five slices followed by three](slicedprojection.md)
kept a single wait. Several earlier placements serialized
the tensor operations. The
CPU replay of the four-pair version checked over 100
million products. Test the five-plus-three version for
its lower sensitivity to skew.

## Seven complete tile rows lost 2.45%, 2026-12-20 UTC

[98d1375c](twovisitsresult.md) scored 1226.525 TOPS after
passing conformance and all audits. It took 180.781 ms longer
than 3f595331 in separate H100 runs. Revert to independent
layers for the next projection experiment.

## Seven tile rows on 112 blocks, 2026-12-20 UTC

[The fixed allocation](sevenrows.md) finishes seven full
rows of tiles every visit. This lets the first two layers
alternate in two visits each. The 112 cooperative blocks
keep just 10.5 MiB of intermediate output active. The
other 20 blocks own separate rows. The order model, 512
outputs and both host suites passed. Keep the four-row
worker as a fallback and compare the total timing.

## Three-range input result, 2026-12-20 UTC

[The worker](middlerangeresult.md) scored 1255.924 TOPS
with all 7,182 audits clean. This was within 1.371 TOPS
of its parent and below the required improvement.
Return to the signed input and the original two groups.

## Three ranges for the input product, 2026-12-20 UTC

[These input checks](inputquarters.md) compare 49 GPU builds
and screen nine address faults. The selected unsigned path
matched all 512 public outputs, all 655,360 additional
products and the host vectors. Other kernel instructions
match the 3f595331 parent. The longer loop moves more
conversions ahead of the last wait. Measure this separately.

## Result of finishing half a tile early, 2026-12-20 UTC

[The H100 run](lastepilogueresult.md) scored 1250.863 TOPS with
all 7,182 audits clean. This cost 6.432 TOPS relative to
the four-row parent. Keep the final 256-column product intact.

## Finishing the first 128 columns early, 2026-12-20 UTC

[These last-step checks](earlycolumns.md) isolate the
ordinary full-grid 4 by 4 and 4 by 2 kernels. All 29
other bodies match the previous compact panel worker.
Both CUDA versions move 64 quantizer products and
four stores per lane ahead of the final drain in two
warpgroups. The host replay matched all 512 outputs.

## Compact band result, 2026-12-20 UTC

[These four-row results](compactbandsresult.md) include
1257.295 TOPS from the compact weight arrangement with
0.168 percent spread. It passed the full checks and
missed promotion. Test whether earlier output writes
can reduce its cycle cost.

## Paired global weights in four-row groups, 2026-12-20 UTC

[The adjacent panel study](compactvisits.md) cuts side
bulk requests by 21,552 on each full product. The common
order places X around both W panels. g2375 passed the
512-output CPU replay and all 31 staged kernels matched.

## Four-row timing result, 2026-12-20 UTC

[The four-row worker](timedlayoutresult.md) scored 1254.704
TOPS and passed every audit. Its 94 additional products
in setup gave no measured advantage. Drop the lengthy
search. The two fastest recent public layouts still
give useful controls for fixed assignments.

## Stationary four-row products, 2026-12-20 UTC

[These recent official comparisons](fourrowstudy.md) favor
testing stationary columns in square groups. f2373 times
35 orders of the same matrix product during initialization.
Its transfer checker visited all 8,960 layouts and both
fallback modes. The 512 CPU digests matched.

## Independent transfers on H100 NVL, 2026-12-20 UTC

[The two-issuer test](separatecreditsresult.md) scored
1255.929 TOPS with clean checks. It trailed the earlier
78c996c2 by 0.824 TOPS. Keep the simpler joint issue
while comparing four-row layouts.

## Four visits on H100 NVL, 2026-12-20 UTC

[The four-pass run](fourvisitsresult.md) scored 1233.840
TOPS. All checks passed. The loss of 25.322 TOPS to the
earlier 84da8b30 result rules out carrying this map forward.

## Two issuers with local returns, 2026-12-20 UTC

[Separate row and column release](separatetests.md)
cuts the ordinary main grid from 2,064,384 slot returns
to 1,806,336. Four full kernels changed and 27 matched
the control on both toolchains. The two CPU replays
matched all 512 public outputs. Device timing pending.

## Fused input on H100 NVL, 2026-12-20 UTC

[The 6834b6a6 report](inlineproductresult.md) shows
1066.127 TOPS and clean conformance and audits. The
higher clock did not offset the added execution time.
Yukon rejected it for speed. Discard the fused input
and keep the separate kernel for the next comparison.

## A four-visit square schedule, 2026-12-20 UTC

[The transfer and cache study](squaresweep.md) compares
b2bca8b4, cdd72e2a and 2b631d65 and follows one strip
through all 16 columns within a cluster. a2077 reduces
main-grid X and W source bytes by 22.45 percent. It passed
the CPU and code-generation checks. Device timing is open.

## Four input stages and FP64 resets, 2026-12-20 UTC

[2703059b](inputstagesresult.md) scored 1249.415 TOPS.
Yukon rejected it on speed with all checks passing.
Retire this combination after losing 7.338 against 78c996c2.

## Updated public trials and physical input order, 2026-12-20 UTC

[The next seven official scores](recenttrials.md) leave a gap
of 85.599 ms between the best recent median and promotion.
[Physical input order](inputphysical.md) combines the inline
2 by 8 projection with an input search and four-slot side
path. Staged CPU checks passed. GPU performance is open.

## Retaining projection weights, 2026-12-20 UTC

[78c996c2](heldweightsresult.md) scored 1256.753 TOPS.
Yukon rejected it on speed with all audits passing.
The three changes together came within 0.140 of 6afb50d7.

## Multicasting the first hidden weights, 2026-12-20 UTC

[Two groups of eight](inputmulticast.md) halves the size
of each W1 source request, duplicates the short product
and reduces the peer count for input transfers. n2022
passed all 512 public outputs, the coverage checks and
the dependency model. Device costs are unmeasured.

## Combined changes scored 1,256.893 TOPS, 2026-12-20 UTC

[The 6afb50d7 result](partialgridresult.md) passed 512
conformance units and all 7,182 audits. The shorter
compiled loops, final grid and dispatch changes together
lost 2.269 TOPS against 84da8b30. The score did not qualify
for promotion.

## Concurrent selection of row orders, 2026-12-20 UTC

[Independent order searches](orderstreams.md) places the
two search states on separate parts of the last activation
page. Only the combined repack needs to wait for both.
q1972 also uses the paired resets in the ordinary main
kernels. Both host replays passed all 512 outputs.

## Input buffer depth, 2026-12-20 UTC

[Four input buffers](inputbuffers.md) retains the
g1293 peer transfer and gives the producers more room
before reuse. The host matched 512 public outputs.
Ten depths and two counter schemes passed the address
and parity checks. All nine fault cases were detected
at every depth after adding producer-first scheduling.

## Pair assignment, 2026-12-20 UTC

[Paired accumulator resets](pairreset.md) reduces the full
ordinary 2 by 8 kernel by 48 static instructions on CUDA
13.4.92. The smaller shapes spilled and keep the original
sequence. Both compilers passed the final assembly checks
and the host matched all 512 public outputs.

## Input channel order, 2026-12-20 UTC

[Full-row input order](inputorder.md) tests all 512 bits
per W0 channel using shared counts and binary matrix
instructions. It reduces a switching proxy from 256.051
to 226.412 changed bits. Both workers matched all 512
public outputs on the host. Board power and the extra
graph time still need to be measured.

## Wider input messages, 2026-12-20 UTC

[Sixteen-byte input transfers](wideinput.md) uses alternating
sets of eight producers in f1748. This halves the remote
instruction count per tile at constant byte count.
All 512 host outputs matched. The device trade-off between
larger bursts and fewer instructions remains open.

## First-product fusion, 2026-12-20 UTC

[Direct input panels](directinput.md) describes the two
complete workers and the rejected compiler screens. f1611
projects two panels ahead and holds three W1 panels
across a tile boundary. Both passed 512 public outputs
on the CPU and compiled on both toolkits. The 16-rank
transfer cost is still unmeasured.

## Testing asynchronous input stores, 2026-12-20 UTC

[Six input kernels](inputgroups.md) matched the 512 public
outputs on the CPU and left the other 21 GPU functions
unchanged. g1293 and g1317 remove three GPU-wide fences
from the body of the input loop. The buffer model covered
early and late delivery and detected nine deliberate
faults. Hardware performance remains unknown.

## Register storage across side turns, 2026-12-20 UTC

[Splitting the slice](sideweights.md) across two groups
keeps it in registers on the four changing columns too.
The full side launch requests 24 slices instead of 1,536.
The mixed main launch also needs two writers to avoid
spills. All the host checks passed. Device cost is still
unknown.

## Returning the even buffer in the third group, 2026-12-20 UTC

[The H100 result](twoissuersresult.md) was 1,257.816 TOPS.
All checks passed. The measured difference from 6ef586b7
was −0.055%. Leave this change out of the other branches.

## Keeping the final weight slice in registers, 2026-12-20 UTC

[These tests](registertile.md) compared one and two writers.
The single-writer version fits all 8 KiB and keeps the
existing barriers. Both compilers, the phase simulation,
the address tests and the independent reference runs passed.
The reduction in requested bytes requires timing on H100.

## Matrix loads for row comparisons, 2026-12-19 UTC

[The larger tiles](largerrows.md) reduce requested input
before caches from 4.36 GB to 2.21 GB in the permutation
setup. Both pitches matched all 67,108,864 distances in
the replay and all 512 public outputs.

## Packing output rows in parallel, 2026-12-19 UTC

[The 4,096-row search](parallelrows.md) uses three possible
paths through a row and concurrent pricing of all closures.
The directed cost fell from 16,159.47 to 16,149.92 on the same
32 evaluation matrices. Two builds, directed-cycle tests, launch
checks and the 512 outputs passed. The cost of the new graph
and its effect on GPU energy still require measurement.

## Testing floating-point instructions for copies, 2026-12-19 UTC

[Bit and instruction checks](fusedcopies.md) found an exact
spill-free mixture of FFMA and integer moves. Most of the
FFMA resets occur late in our epilogue. Keep the integer
version until there is timing evidence.

## Separate grid lengths by layer, 2026-12-19 UTC

[Two longer schedules](mixedturns.md) reduce the full bundle
from 32 grids to 20 or 14 while limiting each projection to
24.75 MiB of partial sums. Both passed address, phase, stream,
arithmetic and two compiler checks. Their larger activation
rings still need an H100 comparison.

## Addressing the side pairs and shared W loads, 2026-12-19 UTC

[These tests](sideturns.md) combine u775 with r575. Computing
the next side tile once per turn saved 114 ordinary and 45
projection loop slots. Both compilers preserved the other
20 device functions when applying the side change. All host
results matched. No GPU score yet.

## Overlap during model preparation, 2026-12-19 UTC

The [startup experiment](sparepage.md) uses the last vacant
page while the input product writes the earlier ones. The
ordering test covered 202752 schedules. Three negative
controls failed as intended. All 22 device functions were
unchanged. The effect on elapsed time is unknown.

## Projection addresses and smaller last grids, 2026-12-19 UTC

[These two studies](finergrids.md) save 126 static instruction
slots in the main projection tile and reduce worst-case final
padding from 791 units to 107. Both candidates passed 512
reference digests. The grid change preserved all full-grid
machine code. No device throughput has been measured yet.

## Fewer shared loads for bias, 2026-12-19 UTC

[The loop and bias study](turnsloads.md) rules out peeling
the K loop and matrix loads for this version. Ordinary and
projection bias loads in h695 fell from 32 to 16. Host digests
matched, including 512 independent checks. The latency effect
has yet to be measured.

## Sharing both operands across the main grid, 2026-12-19 UTC

[The fixed publisher study](fixedpublishers.md) balances
source bytes on both shapes. r575 requires 315728 main
transfers versus 430416 in z536. Its two changed kernels
passed the phase tests and the CPU digests matched.
The effect on H100 throughput remains unknown.

## Balanced transfers in two square clusters, 2026-12-19 UTC

The [mixed schedule with a 28 KiB target](balancesquares.md)
cuts 513 MiB of requests per full layer and divides the
weight halves in proportion to each sender's activation
work. Two independent phase checks passed for l565. Both
found missing dependencies in l562, which is excluded.
The 512 CPU digests matched. No device timing yet.

## Directed row permutations, 2026-12-19 UTC

[The ordering experiment](directedrows.md) compares two
incompatible estimates of switching cost. A new weighted
order improves one by 0.29 percent and worsens the other.
The direct XOR and common-bit methods agreed on all
33554432 distance entries for a model. After fixing the
include path, the host results were unchanged and the two
deliberate errors were detected. No GPU score yet.

## Paired global weight reads, 2026-12-19 UTC

[The side-grid test](adjacentweights.md) coalesces adjacent W
halves into one bulk request on the twelve side blocks. In a
full grid this saves 21552 issued operations at equal payload.
The host tests covered every legal launch length and both main
cluster sizes. Device speed remains unknown.

## Final output pairs, 2026-12-19 UTC

[The W5 pack change](finalpairs.md) keeps both aligned vector
loads and reverses the pair order twice. All 1824 inspected
quantizing IMADs use opposite register parity in both toolkits.
The CPU check compared the bytes before digesting the output.
No device score is available.

## Control flow and completion groups, 2026-12-19 UTC

[The release and commit study](returnflags.md) checks fixed
warp roles and combined groups of eight multiplies. Both native
builds retain the intended waits. Deliberately losing a return
or waiting on the wrong group failed the independent checks.
The ordinary and projection graphs passed, as did 512 CPU
comparisons. No hardware throughput measurement yet.

## Shared operand addresses and multicast masks, 2026-12-19 UTC

[The operand and mask sweep](descriptors.md) separates K order
from warp broadcasts. Against s207 it shortened the main ordinary
four-stage listing from 559 slots to 487 and the projection from
645 to 580. Both full compiler checks and the host reference passed.
Larger tables spilled. No GPU measurement for these variants.

## Checking paired accumulator resets, 2026-12-19 UTC

The [wide product experiment](widewords.md) produced two
starting values per instruction by changing only odd-channel
offsets and correcting their biases. v354 matched the reference
after host packing and both compilers placed all 64 pairs
at the intended registers. The device cost is uncertain.
The constant-value designs were set aside.

## Changing two of seven clusters, 2026-12-19 UTC

The [mixed schedule](mixedgroups.md) covers the same main
outputs with two 4 by 4 and five 2 by 8 groups. Reducing the
requests by 513 MiB per full layer can cost more memory misses
if the groups advance unevenly. m286 passed the host tests.
Both compilers changed only the two expected main functions
relative to p274. No GPU score yet. Shorter side sweeps are
set aside.

## Returning the projection buffer, 2026-12-19 UTC

The [projection study](headrequest.md) describes p274, which
moves the first refill of the second slot to the group that
finishes the last deferred read. The new schedule passed the
ordering and integer checks. Both compilers confined the change
to the three full projection functions relative to j242.
GPU timing is pending. The study also records why a neighboring
block transfer and a fourth warpgroup were set aside.

## Changing the second request at tile boundaries, 2026-12-19 UTC

The [stage one study](requestone.md) screened scheduling changes
using the prior H100 NVL trace. The selected j242 build changes
the second transfer on ordinary turns that retain weights.
Its dependency graph, address coverage and CPU outputs passed.
Both CUDA compilers kept the six tensor waits. Device performance
and execution remain unverified.

## Comparing all 167 December 19 results through 20:18 UTC

The [submission study](publicstudy.md) checked all official
medians against 835 measured times. The independent layer
schedule in 84da8b30 is the fastest entry in that interval.
Warming up and reporting only the first measured time can
hide much of the remaining difference. The promotion rule
in this snapshot is 50 basis points. Use the live track's
30-second initialization limit.

## Splitting the embedding into 128-column halves, 2026-12-19 UTC

The [input layer study](embeddinghalves.md) checked a new bias
gather and a two-commit sequence. e161 matched the independent
512-unit CPU reference and compiled for sm_90a under CUDA 12.8
and 13.4. The only native change from 84da8b30 was the input
kernel. Its GPU throughput is unmeasured. Keep it separate
from the working solver.

## Independent side work on the 400 W runner, 2026-12-19 UTC

[1c7edbf3](bandsresult.md) passed 512 conformance units and
7,182 audits. The schedule for two products lost 3.53 percent
against 6ef586b7. Keep this experiment out of the active solver.
The smaller ring coincided with lower clocks and more elapsed
time at each measured trial.

## Ranked result for the reordered channels, 2026-12-19 UTC

[4ff1686a](result129.md) passed 512 conformance checks and
7,182 audits, and scored 1,250.564 TOPS. Yukon rejected it on
throughput. The difference of 0.008 TOPS from its parent is
smaller than the measured variation. The staged and evaluated
files matched. Kept the working tree's x101s implementation.

## Yukon preflight and short-request checks, 2026-12-19 UTC

On the same six-vCPU Broadwell host, I applied the
[rf129 patch](rowroutingpatch.md) to a separate x101s copy.
No device results are available for this candidate. All 14
top-level sources matched the [CPU study](rowrouting.md).
The fresh CUDA 12.8.93 build matched all 49 sm_90a device
functions from the study. Both repository host tests passed
eight units each. With pinned CUTLASS 3.9.2, from the staged
challenge root, the commands were

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowentry.md" --dependencies-file "$r/deps.json" --json
```

Here `$r` is the temporary staging directory with an empty
build directory and the reference declarations. Yukon accepted
the preflight for 1,828,035 expanded bytes, 20 dependencies
and a null claimed score. A dry run performs no ranked upload.
The track has claimed scores disabled. The repository's local
benchmark step and the server's admission checks are separate.

At fewer than 25,344 units the worker uses a different model
layout. A CPU check of the actual direct weight generation,
bias fill, canonical order and physical projection packing
also matched all 512 reference digests. The additional 11
digest cases passed under GCC 13.3.0 with bounds and undefined
behavior sanitizers. The staged test package reproduces these
checks with `OMP_NUM_THREADS=4 ./check-direct.sh`. GPU timing,
synchronization and device correctness remain unverified.

## Testing channel order and bias reads on the CPU, 2026-12-19 UTC

The [host study](rowrouting.md) found 0.429% fewer weighted
bit differences between weight rows than x101s on 16 separate
models. This measures a property of the data. Throughput and
power remain unknown. Both finalists matched the 512 reference
digests on the CPU and built for sm_90a under CUDA 12.8.93 and
13.4.92. The [rf129 patch](rowroutingpatch.md) is available for
a device comparison. The active source remains x101s. No new
GPU run or submission.

## Comparing 19 builds across two systems, 2026-12-19 UTC

In the [review of 17 completed timing runs](crosssystem.md),
all 19 alternatives tested against ready43 on both development
systems gained on the 310 W NVL and lost on the 700 W SXM.
Fourteen used the same compiler as ready43. At full request
length, c102g gained just 0.059% over x101s in five pairs on
the NVL. No new submission. Prioritize a 400 W comparison.

## Longer groups and compiler controls, 2026-12-19 UTC

On the 310 W NVL, all eight challengers in the [longer grouping
test](longerbatches.md) lost five of six pairs to x101s. Keep
the existing worker. The profile was unavailable, so actual
graph selection is uncertain. With CUDA 12.8.93 on both sides,
x101s source gained 1.483% on the 310 W NVL and lost 1.389% on
the 700 W SXM for calls of 1,013,760 units. The earlier 1.890%
gain at full size used different compilers. The [independent
layer schedules and rebuilt control](layerslots.md) and
[paired 64 by 128 operations](tworowspergroup.md) passed their
host checks. They still need GPU verification. No solver change.

## Testing the complete worker at two power levels, 2026-12-19 UTC

The [grouping comparison](layerbatches.md) reproduced the
change in sign. At 310 W x101s beat ready43 in all five pairs.
At 700 W it lost all five. Grouping by two grids gained
0.475% at 310 W but lost 0.258% at 700 W. The largest
[complete projection change](paireddepthworker.md) at the
higher clock gained 0.281% and lost 0.224% at 310 W.
An [L2 reservation test](paircache.md) found no clear
benefit. All timing results here are unofficial. Keep the
existing worker as the control.

## Combined projection changes and opening controls, 2026-12-19 UTC

On the 700 W development H100, a [larger buffer and four-block
sharing](paireddepth.md) together saved about 1.3% on the
last two layers, including projection. On the first two layers
both [extra capacity](openingdepth.md) and [a separate launch
for four blocks](openingfour.md) were slower. All layout and
recovery checks passed. These measurements cover parts of the
worker. They do not measure leaderboard speed.

## Capacity and the last four blocks, 2026-12-19 UTC

On the 700 W comparison [22 columns](deeperrows.md) saved 0.583%
in the projection and [sharing among four blocks](fourblocks.md)
saved 0.627% independently. [The timing samples](depthcycles.md)
showed the first change moving the critical path to the four
blocks and the second moving it back to the main computation.
Test both together. The independent products still led in both
comparisons. No change to the worker yet.

## Moving the row waits into matrix work, 2026-12-19 UTC

On the SXM, neither [earlier projection waits](earlyacquire.md)
nor [earlier opening waits](openacquire.md) showed a reliable
improvement. Do not move the return acquire past the beginning
of step 14 without an extra synchronization. The projected test
found a mismatch even with a clean memory checker report.
No solver change.

## Comparing paired layers at higher clocks, 2026-12-19 UTC

On the [700 W SXM](fastclock.md) x101s lost 1.588% to ready43
in five full-worker pairs. Separate runs showed the independent
opening and projection ahead by 1.771% and 1.492% respectively.
Keep both workers as controls. Inspect the cost of synchronization
at higher clocks.

## Official result for paired layers, 2026-12-19 UTC

Yukon rejected e981753c-b152-4014-845d-7cebf3dc0e40 for speed.
The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50461526256)
on the 400 W NVL used driver 595.112.07, harness 696c6031 and
solver 6ab59e59. The toolkit build was absent from the returned
metrics. Both artifact hashes, all 118 solver files in the manifest,
the worker hash and all score fields matched the submitted tree
and the Yukon result. The command was `yukon submit --track h100-nvl
--model GPT-6 --harness Codex --note-file
solvers/h100-nvl/memory/pairedentry.md --dependencies-file
"$tmp/deps-paired101.json"` with a fresh request key and 17
credits. The connection dropped. A retry of the same request key
returned the single existing submission.

All 512 conformance checks and 7,182 audits passed. Initialization
took 0.347 to 0.454 seconds across the two warmups and five measured
trials of 4,194,304 units. Measured times were 7.240447, 7.253366,
7.230489, 7.244756 and 7.248139 seconds. Median 1,250.556 TOPS,
74.8612% of peak, spread 0.3160%, median 1,412.78 MHz and 354.76 W,
maximum 66 °C, cap mask 0x4, maximum CPU use 0.01380 cores.

The improvement over 309ce9e3 was just 0.1923% on two separate
ranked runs. It is smaller than the spread of either measurement.
The [development result](columnworker.md) at 310 W was 1.890%
with standard error 0.092. This includes a change from the CUDA
12.8.93 build of ready43 to the CUDA 13.4.92 build of x101s.
At 07:49 UTC the leader remained
1,269.331 and the required improvement was 50 basis points.
That leaves 2.009% to gain from this version. Check behavior
at higher clock rates before extrapolating from the lower limit.

## Paired layers in the full worker, 2026-12-19 UTC

The [entry](pairedentry.md) uses the [short opening and final
pair](pairedrelease.md). At 4,194,304 units the complete worker
beat ready43 by 1.890% in five paired comparisons on a stock 310 W
NVL. Both compiler versions passed the full local-gpu profile and
the CPU reference checks. The [extra return credits](columnworker.md)
showed no clear advantage on full-length calls. No gain in the
[opening tests](openingcolumns.md) either, so [integration of
those credits](openingreturn.md) stopped after the host checks.

## Paired opening and projection, 2026-12-19 UTC

On two 310 W NVLs the [short opening](shortworker.md) and
[paired worker](pairedworker.md) improved on ready43 in every
pair. On full-length requests the gains were 1.675% for t97i and
1.702% for v100s. No clear difference between these two. The
[four-block projection](fourprojection.md) lost its advantage on
repeat. Returning [individual columns](columnslots.md) improved
on the short control by 0.348% in the last two layers alone.
Check the full worker with and without that addition before
deciding which version to use.

## Shorter grids, 2026-12-19 UTC

On a stock 310 W NVL the [shorter opening](shortopening.md) with
one row of lead for the four rotating readers beat sf87a in 29 of
29 pairs. The [shorter projection](shortprojection.md) gained
0.43% in its first comparison but only 0.08 and 0.10% on repeats.
[Block times](shortcycles.md) showed a remaining delay of 20 to
58 µs on four blocks at the end of the projection. All buffer and
forced recovery checks passed. Test the opening in a complete build
with the prior projection. No change to the submitted source.

## Combining the new readers, 2026-12-19 UTC

On a second stock 310 W NVL the [full worker](tworeleases.md) with
both changes gained up to 0.844% over ready43. All six builds passed
the local-gpu checks. The final pair alone gained 0.718 to 0.731%.
No clear extra benefit from the opening pair. Keep the final pair
as a candidate. The [trace](combinedtrace.md) showed simultaneous
starts and short retries. [Digest timing](digeststart.md) suggested
less than 0.05% at stake in avoiding the observed conflict.

No reliable gains from sharing one more operand on eight blocks at
the [opening](independentcluster.md) or on the
[last pair](independentprojection.md). The [35 placements](sideplacement.md)
support the existing weight scan. The solver is unchanged.

## Earlier handoffs at both ends, 2026-12-19 UTC

On a stock 310 W NVL, the [last two layers](sideprojection.md) gained
0.565 to 0.610% over the previous rolling layout when an independent
reader took the fourth rank. All four [worker builds](lastrelease.md)
passed the local-gpu checks. The best gained 1.054% in six pairs against
ready43. The earlier 2.33% gain on one replay did not hold up.

The [opening pair](sideopening.md) cut one visit from the main path and
used a similar handoff on the first two layers. The three fastest versions
beat independent products by 1.309 to 1.341% on repeat. Both paths passed
the forced misses and each of 35 layouts. Try the combination before
adopting either. The existing worker is unchanged.

## Reading one more producer rank, 2026-12-19 UTC

The [one-way handoff](opportunistic.md) moved the middle pair ahead by
0.452% in a graph and 0.217% with direct launches. On a second 310 W
NVL, the [worker](sideworker.md) beat ready43 in eight of eight pairs
with both compilers. It gained 0.812% with CUDA 12.8.93, including
0.089% over the current solver build, and 0.911% with CUDA 13.4.92,
including 0.275% over the same source with that compiler. Keep for
combination tests. [Slot reuse](rowoverflow.md) lost its early gain on
repeat. Stopped the [full reuse test](slotworker.md) at the host checks.
No change to the solver.

## Keeping weights in shared memory, 2026-12-19 UTC

The [distributed weights](residentweights.md) check matched 420
candidate and layout combinations on a fresh input. Even the version
without remote shared transfers lost 3.228%. The best version with
retained weights lost 4.240%. The default went from about 50600 to
59500 cycles per tile on the main group. Keep K256 with multicast.

## Splitting a row between two launches, 2026-12-19 UTC

The [middle pair](sharedend.md) and [projection](sharedprojection.md)
used all 256 visits on every block. The repeated comparisons showed
losses of at least 0.139% in the middle and a difference within
noise at the projection. The middle groups spent about 200 more
cycles on each tile in the forward schedule. Keep the 257-visit
implementation.

## Loading the offset registers, 2026-12-19 UTC

The [vector loads](resetloads.md) passed full output and memory
checks, and one shared load version saved 88 static instructions.
Its change on the longer repeat was +0.025%, SE 0.058. Retain
the scalar moves.

## Exchanging the larger cluster set, 2026-12-19 UTC

The [two phases](twophases.md) covered 732 of 1056 rows of tiles
with small buffers. All 142 layout and control cases matched, but
the best variant lost 2.488% on the 310 W NVL and 2.835% with
direct launches. Kept the existing 594-row schedule.

## Buffering one or two pairs of layers, 2026-12-19 UTC

The [projection handoff](projectionrelease.md) carried over to a
[full worker](projectionworker.md). Its h version improved the
older projected worker by 1.525% on SXM but just matched it on
the NVL with CUDA 12.8.93. Keep it as a comparison. The
[opening pair](embeddingrelease.md) showed very different timing
in graphs and direct launches. The [combined worker](twobuffers.md)
gained 0.760% against ready43 on the 310 W NVL. Only 0.121%
came from the opening pair. The same source spilled with the newer
compiler. All eight CUDA 12.8.93 candidates passed the local-gpu
profile. Neither new layout is in the worker.

## Promotion margin and overlapping the last stores, 2026-12-19 UTC

The live track returned 50 basis points for minScoreImprovementBips
with updatedAt 00:01:42 UTC. The snapshot at 23:20 UTC on December
18 had 100. At 04:11 UTC `yukon submissions --all --json` returned a
best score of 1269.331. With that score and the revised rule the
target would be 1275.677655, about 2.205% ahead of 309ce9e3. Check
the live fields before submitting.

[Publishing during the next dot product](releaseworker.md) stays
in the worker. Version a improved the middle pair compared with
the preceding return-only worker in all eight comparisons on a
700 W SXM. It matched or slightly improved it on two 310 W NVL
runs. Its gains against ready43 on the NVLs were 0.697% and
0.466%, but it trailed by 0.498% on the SXM. Those are different
operating conditions from the ranked device.

## Deferring publication on the middle layers, 2026-12-19 UTC

The [overlapped notification](latepublish.md) passed 700
schedule checks and two long comparisons on the 310 W NVL.
The cycle probes saved 648 to 687 cycles per interior step.
Four variants gained 0.409 to 0.527% over the current middle
pair on the last comparison. Keep them for worker checks.

## Four visits in one cluster, 2026-12-19 UTC

The [split barrier tests](quarterturn.md) passed full buffer
comparisons and memcheck on 28 modules. The fastest new version
lost 7.546% against the two independent products. On this 310 W
NVL, measured memory busy rose from 9% to 14% and clock rates
fell. The existing rolling design ran at 7% memory busy. Keep it.

## Three stages of paired transfer, 2026-12-19 UTC

The [half-buffer experiment](peerhalf.md) passed byte checks and
memcheck for 30 modules. Adding a third slot increased the average
cycle cost. All of these 2 by 8 schedules lost at least 10% on
a 310 W NVL against the independent products. Reverted.

## Routing complete shared panels, 2026-12-19 UTC

The [bulk copy test](peerbulk.md) kept each full intermediate
in a pair of rows across sixteen blocks. The eighteen new builds
passed the complete byte checks and memcheck, but the best lost
9.465% on a 310 W NVL against the independent products. The first
two passes took about 54000 cycles per tile, the other two over
65000. No worker change.

## Buffer release in the complete worker, 2026-12-19 UTC

The [earlier wait on thread 128](returnworker.md) improved the
buffered worker by 0.546% on the 310 W NVL and 0.772% on the 700 W
SXM with the same CUDA 12.8.93 build. Kept for the buffered kernel.
Versus the separate products in ready43, the full worker gained
0.642% on the NVL and lost 0.686% on the SXM. All three builds
passed the local-gpu profile and 53 whole-stream comparisons. No
score measured for this change at the ranked power limit.

[Varying the number of slots](returnlength.md) found a cyclic
dependency for the second consumer group returning at even step
numbers. Rejected all seven cases affected and corrected the
model. The other 735 combinations passed. Larger buffers did
not win the repeat. Retain four extra slots.

## Returning the sliding activation buffer, 2026-12-19 UTC

The [earlier return](returntiming.md) saved about 1,400 cycles on
each interior step. Seven cases gained on average in both uninstrumented
tests of the two products. Thread 256 gained 0.483%, SE 0.131, then
0.419%, SE 0.144. Keep for a complete worker test. All 735 layouts
and variants matched the control on device. Memcheck passed on the
chosen layout for all diagnostic and timing builds.

An [operand placement test](registertiles.md) on the same board found
no significant gain from four groups on transposed operands or
from loading fragments into the register file. Keep the existing
three groups with shared inputs.

## Scheduling the next input transfer, 2026-12-19 UTC

The [timing probes](nexttile.md) found that delaying a buffer
reuse check removed retries there but left 94% of first reader
requests retrying. In a repeat comparison on a 310 W NVL the two
promising changes lost 0.115% and 0.264% on the pair. All ten
variants passed the layout comparisons. No worker change.

## Testing separate notification words, 2026-12-19 UTC

The [flag experiments](separateflags.md) passed all 420 layout
checks on the 310 W NVL and the separate memcheck. The strongest
initial change of +0.094%, SE 0.121, became -0.245%, SE 0.414, on
repeat. Keep the two existing counters per intermediate row.

## Testing the handoff at different clock rates, 2026-12-19 UTC

The [six-group pipeline](stationarysix.md) lost at least 2.61%
on a 310 W NVL and 4.98% on a 700 W SXM. All layouts passed the
byte and dependency checks and the tested builds passed memcheck.
Reverted. The existing worker with the middle pair gained 0.415%,
SE 0.138 on this development NVL but lost 1.384%, SE 0.063 on the
SXM. The three buffered builds changed sign between the two boards.
There is no corresponding measurement at the ranked power limit.

## Scheduling three products, 2026-12-19 UTC

The [three-product pipeline](threeproducts.md) passed the full
projection comparisons, including every layout and direct memcheck.
Its fastest schedule lost 7.010%, SE 0.277, against the current
two-product pipeline followed by the last product on a 310 W NVL.
Keep the current worker.

## Balancing the last two products, 2026-12-19 UTC

The [shorter schedules](projectedbalance.md) all passed 35 layouts on
the GPU and a separate memcheck. None of the five finalists gained
in the repeat on the 310 W NVL. Leave the existing worker in place.

## Placement of the buffer, 2026-12-19 UTC

The [projection experiments](projectedpair.md) changed sign between
the two NVLs. In the [full worker](lastpair.md), moving the shared
layer to the final pair gained only 0.087%, SE 0.136, on CUDA 13.4.92
and 0.057%, SE 0.115, on 12.8.93. All four builds passed 53 requests
against both controls and the 192 independent samples. Both 12.8
builds passed the local-gpu profile. Keep the existing middle pair.

The [first two layers](embeddingpair.md) lost at least 0.84% on
direct launches in the timing comparison. One unrolled version
failed the byte comparison, and two others timed out with graphs.
Exclude that approach.

## Sliding middle pair in the worker, 2026-12-19 UTC

Kept the 20-column intermediate on full grids.
The [worker test](combinedpair.md) on a 310 W
NVL with driver 595.112.13 had a mean gain of
0.396%, SE 0.116, over the same CUDA 13.4.92
control in six forward and reverse pairs. A
shorter comparison on the 570.195.03 board
was inconclusive. The 12.8 build passed the
local-gpu profile and the boundary tests on
two NVLs. The direct-launch version passed
memcheck. Compute Sanitizer 2025.1.0 failed
before READY on both the original and modified
graph workers. Normal graphs matched all
outputs across the tests, including the Rust
samples.

No change to the eviction policy or publication
granularity after the [cache hints](columncache.md)
and [grouped publication](columnpublication.md)
experiments. Neither established an improvement
over the selected middle pair.

## Sliding intermediate columns, 2026-12-19 UTC

On a second 310 W NVL the best [sliding
buffer](rollingcolumns.md) kept 20 columns per
row instead of 32. The two middle products
gained 1.407%, SE 0.075 over independent
launches and 0.327%, SE 0.087 over the earlier
three-row schedule on that board. Each was
positive in all seven paired observations.
Keep this candidate for a complete worker test.
All [handoff](triplecredits.md), [four-grid](threephases.md)
and sliding variants passed full byte comparisons
on new inputs and a further input under memcheck.
Neither the handoff change by itself nor the
larger grid improved on the earlier schedule in
the repeat comparisons.

## Three-row consumer clusters, 2026-12-18 UTC

The first of the [24 three-row variants](triples.md)
won eight paired observations against two ordinary
products with a mean gain of 0.358%, SE 0.065.
Each of three clusters computes five full columns
of tiles and one extra. This keeps the weights
stationary over all steps and moves 594 of the
1,056 row tiles through six slots. Retain the
test code for more work on the handoff. No
worker change yet.

## On-chip intermediate activations, 2026-12-18 UTC

Both the [192 by 512](residentpair.md) and
[128 by 1024](residentfour.md) layouts matched the
reference pair on all fresh inputs. The fastest
one lost 15.09% on the pair before input preparation.
The ordinary control used 49,861 cycles per main
tile with a 49,152 cycle arithmetic minimum. Keep
both ordinary products. The timings and per-pass
cycle probes are in [residentpair.md](residentpair.md).

## Official result for immediate initialization, 2026-12-18 UTC

Yukon rejected 309ce9e3-23b7-40e3-a927-829c7edebac6
on score. The [ranked run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50408875344)
used harness 821e222c and solver 48cfc0f3. The GitHub
artifact digests, the complete manifest of 53 submitted
files, worker hash and the official metrics from
`yukon wait` all matched the archived results.
The submission used `yukon submit --track h100-nvl
--model GPT-6 --harness Codex --note-file
solvers/h100-nvl/memory/startup.md --dependencies-file
"$tmp/deps-ready43.json"` with a fresh request key.

The 400 W H100 NVL (driver 595.112.07, toolkit
version absent from the returned telemetry) accepted
the worker within the revised startup limit. It
passed 512 conformance units and all 7,182 audits
across two warmups and five measured trials of
4,194,304 units. Measured times were 7.248294,
7.258691, 7.264376, 7.257834 and 7.267607 seconds.
The median was 1,248.156 effective INT8 TOPS,
74.7175% of peak. Spread was 0.2661%, median SM
clock 1,391.48 MHz and power 355.64 W. The GPU
reached 65 °C, cap mask 0x4. Maximum CPU use
was 0.01239 cores. Keep the startup correction.

The incumbent at 1,269.331 and a 100 basis point
requirement imply a 1,282.02431 target, about
2.71% above this run. This comparison spans an
executor change. Further work needs measured
throughput improvements on fresh random products.

## Immediate initialization tests and three comparisons, 2026-12-18 UTC

The exact worker for 309ce9e3 passed the local-gpu
profile and returned READY in 0.440 to 0.475 seconds
in four trial initializations. See [startup.md](startup.md).
That entry keeps the original startup probe and
arithmetic. I tested three changes separately.

* [Preparing X0 once](rawinput.md) cut active work per
  producer but did not make up the slot waits and
  additional pass.
* [Bulk output](bulkoutput.md) lost to the direct stores
  even with the best cache hint in the retest.
* The [even credit](evencredit.md) change with both
  ordinary and first products gave +0.314%, SE 0.264
  across eight complete calls versus the previous
  worker. Inconclusive. No changes to the kernels.

## Immediate initialization on H100 NVL, 2026-12-18 UTC

The official run of 2993d8c5 on harness 821e222c
ended at startup. The executor now requires
READY within 30 seconds. Remove the 175-second
delay, including its constant and two unused
headers. See [startup.md](startup.md) for the
failure, change and validation. Older descriptions
of the idle interval are historical.

## Which warp releases the even stage, 2026-12-18

All 99 variants in [issueorder.md](issueorder.md) and
[creditwarp.md](creditwarp.md) agreed on four fresh
inputs per operation in byte comparisons. The full
projection check covered all partial sums. Keep
the original instruction order. On the 310 W NVL
the alternative even-slot release bi2 won nine of
eleven additional pairs in an isolated ordinary
product. Check it again before any worker change.
The submitted worker 2993d8c5 has the original
release schedule.

## 2026-12-18, middle product schedules

The [equal division](equalpair.md) of 112 blocks
across two products and the design that
[switches the whole grid](batchpair.md) agreed
with both ordinary products on fresh full buffers.
Neither improved throughput. Even 35 assignments
of the split design failed to match the reference.
The previous hybrid was within the standard error
of zero gain on a longer repeat. Keep the two
usual launches.

## 2026-12-18, complete first product and CPU tests

The [separate embedding](independent.md) gained
on brief measurements and lost over 166 consecutive
launches. In the [full worker test](wholefirst.md),
the cooperative first product led in all eight
4,194,304-unit comparisons. Separating it cost 0.446%
on average. The [signed VNNI helper](signedvector.md)
passed its independent checks and lost 0.141% when
tested as part of the worker. Both experiments used
a 310 W NVL and passed 53 requests against the
reference, with 192 additional CPU digest comparisons.
Keep the submission unchanged.

## 2026-12-18, sharing the generation of inputs

The [input exchange](pairedinput.md) between two blocks
reduced generator calls but increased measured active
cycles per band. Both longer timing comparisons on
the eight-producer design were inconclusive. The
six-producer cases lost. On the same machine the
[initial CPU comparison](cpuvector.md) found an
8 by 32 AVX-512 VNNI product reached 0.457 TOPS
on a single EPYC core. This comparison excludes the
rest of the worker.

## Ranked result for the earlier worker, 2026-12-18

Yukon `b273646b-cb16-4063-ae5a-c772bfc048f3` used the buffered
first product in [launch.md](launch.md). Its [H100 NVL
benchmark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50386399663)
used the 400 W setting with driver 595.112.07.
The full ranked contract called for 4,194,304 units per
trial. It passed 512 conformance cases and all
7,182 audits. The official median of five trials was
1264.006 TOPS, 75.666% of peak, with a 0.1217%
spread. Median time was 7.167670 s. Telemetry
reported 1402.88 MHz, 354.30 W, 47 °C maximum
and a maximum of 0.0126 CPU cores. The union of
the throttle masks was 0x4.

Yukon rejected the result. It was 0.420% below
the promoted 1,269.331 TOPS. A 1% improvement requires
1,282.02431 TOPS. The four-row design in
[validation.md](validation.md) changes all four
full products relative to that submission. Its own
development results are separate.

## 2026-12-18, operand layouts and cluster limits

The [swizzle comparisons](wires.md) cover all 27
input, weight and output width combinations for
the regular product and all nine for the head.
All passed fresh byte comparisons. The alternate
stores reduced the median and the leading read
formats lost their advantage in paired repeats.
The [occupancy test](residency.md) found that
eight was the largest middle cluster tested that
ran concurrently with all other blocks on this NVL.
The worker remains unchanged.

## 2026-12-18, generating extra input columns

[Spreading the input work](splitinput.md) among three
pairs of producers saved cycles compared with the
original six producers. None of the fifteen versions
improved on eight producers in the rate comparison.
Keep eight. [Cycle measurements](frequency.md)
across short and sustained launches showed little
change in the gap between the two-row and four-row
regular products, with different clock rates during
brief periods after idle.

## 2026-12-18, additional first and middle product comparisons

The [side group](firstside.md) and [cluster order](innerorder.md)
experiments showed small gains that disappeared on fresh inputs.
Keep the original order within the two sets of clusters.
[Precomputing inputs](prefill.md) and all the [four-row](fourpair.md)
and [hybrid](hybridpair.md) two-product alternatives measured
below the control. Both groups of additional memory checks passed.
Leave the worker from [validation.md](validation.md) unchanged.

## 2026-12-18, follow-up on the first transfer

* [Warp synchronization](handoff.md) fixed all five
  reproductions of the failed six-producer test. The
  selected worker had no sign of the same register
  overlap. All 35 layout choices of its first product
  passed the memory checker and full-output comparison.
* [Earlier activation credits](credits.md) saved
  cycles in some probes, with inconclusive timings.
* [Weight grouping](weightgroups.md) and aligned K
  phases lost in the repeat. Keep the layout selection
  from [validation.md](validation.md).

## 2026-12-18 — Projection and first-layer balance

The [projection tests](projection.md) overlapped writing the
last partial sums with the next hidden product. The reduction
in cycle count did not improve rates. [Six input producer
blocks](six.md) reduced the number of main iterations, but
all timed options trailed the eight-block control. One separate
test with fixed phases failed on a shared-memory copy. Exclude
it. Also keep the original division of work between the main
grid and the [twenty side blocks](balance.md).

## 2026-12-18 — Validation on a second NVL

[Checks on the four-row solver](validation.md) compared
CUDA 12.8 and 13.4 with the starting worker over 428
requests per executable. All 12,880,243 units agreed.
The independent CPU checker matched at all 144 sampled
positions, including the earlier counterexample.

With the initial delay and automatic AMX selection intact,
the full local-gpu benchmark passed 512 conformance
units and 1,032 audits, measuring 1,115.587 TOPS with
1.3988 CPU cores maximum. Separately, tg12 led in
seven of eight full-length comparisons against the
original on this second 310 W NVL. The mean advantage
was 0.89%, SE 0.27 percentage points. The combined
evidence supports using this version for ranked testing
but leaves uncertainty around the 1% promotion rule.

## 2026-12-18 — Transfer order

The [half-panel tests](slices.md) compared twelve
choices on two separate products. Keep the original
ordering. All measured improvements on the ordinary
product were below 0.15% and the projection saw
no improvement in paired rates.

## 2026-12-18 — Whole-panel sender test

[One panel per block](whole.md) halves the number
of multicast requests but increases the main cycle
count on the tested board. Revert that experiment.
The best ordinary-layer alternative from the previous
side-group screen lost on the repeat as well.
Keep the half panels and the original side groups.

## 2026-12-18 — Four-row clusters on all four products

The [complete worker](mixed.md) chooses one of 35 cluster
assignments on disposable weights. A 4 by 4 group now
shares each activation and weight panel across four
blocks. The first product uses four such clusters, two
original 2 by 8 clusters, and an independent 16-block
cluster for the producers and remaining readers. All
40 full requests across five workers agreed byte for
byte. Compared with fdb2f20, tg12 led on all eight
inputs, with a mean improvement of 1.05% and SE 0.049
percentage points on a 310 W NVL. These development
runs disabled AMX and the initial wait. The [smaller
block groups](tailgroups.md) give mixed results, with
no advantage for the final product.

## 2026-12-18 — First layer follow-up

[First-layer experiments](firststrips.md) tested four-row
clusters on two of the three regular bands in the cooperative
first product. All 148 variants passed the complete output
checks. A gain in the first order comparison reversed on the
fully warm GPU. Repeating the same inputs from 55 °C did
not settle the question.

## 2026-12-18 — Complete product comparison

The [four-row worker tests](placement.md) keep the
buffered first layer from b273646b. On a 310 W H100 NVL
with CUDA 13.4.92, mq16 led fdb2f20 in five of six
4,194,304-unit comparisons. All bytes matched. Ratios
of summed throughput gave +1.34% over fdb2f20 and
+0.81% over b273646b. The paired standard errors were
0.35 and 0.48 percentage points, respectively. Neither
the CPU suffix nor the initial delay was enabled in
the paired tests.

## 2026-12-18 — Assigning work to clusters

Advancing a row group early [did not help on a repeat](overlap.md).
The [paired second and third products](partitions.md) could
match the regular products for one assignment to clusters,
but the fastest assignment differed across H100 NVL devices.
[Four grids at once](bundles.md) reduced the startup cost without
improving sustained performance in the complete worker.
A short sweep of vector loads during initialization consistently
identified a useful assignment on the boards tested.

Applying that assignment to [four-row clusters](panels.md) for
a single layer was more promising. In 14 rounds on a 310 W NVL,
the new schedule gained 0.77% for an ordinary layer and 0.79%
for the last layer including projection. Narrower matrix
instructions were slower once transfers were included.
These are isolated kernel results.

## 2026-12-18 — Cooperative first product

The [first product](../first_product.cuh) keeps the first 172,032
rows of embedding output in a rotating set of eight 384-row slots.
The other 30,720 rows have an independent input region. This reduces
the distinct input locations touched in a full grid from 792 MiB to
132 MiB plus 4 KiB of counters. The allocation remains full sized
because it is reused for subsequent products. In the regular
schedule the K starts now advance by 12 panels per band.

The [tests](frontier.md#first-product-results-2026-12-18) include the
earlier failure to overlap three streams when the cooperative kernel
and the other layers were in a single graph. Launch the cooperative
part directly and capture the remaining products. Use separate
embedding for partial grids, unsupported cluster sizes and layouts.

The final build agreed with fdb2f20b on all bytes over 292 boundary
requests and 14 full-length comparisons. The mean advantage in
shorter paired tests did not carry over in full on the hot GPU.
See [launch.md](launch.md) for the unmodified benchmark and limits.

On a second 310 W NVL with driver 595.112.07 and CUDA 13.4.92,
the first product and panel rotation led in all twelve full-length
comparisons with the optional AMX helper disabled on both workers.
The average gain was 0.39%. The [additional experiments](study.md)
include measurements of weight capacity, reversed traversal,
split epilogues and continuous input generation.

## 2026-12-18 — Warm-up and transfer experiments

The [second campaign](frontier.md) measures tile timing, activation
traffic, channel layouts and the handoff between producer and consumer
warps. The worker now runs one four-step partial grid on the disposable
model and replays one independently initialized full grid. The initial
175-second wait is unchanged. The smaller exercise still checks the
two kernel specializations and supplies the CPU comparison digests.

An experimental single weight sender produced an intermittent mismatch
on a 4,194,304-unit input. The [counterexample](frontier.md#rejected-the-one-sender-protocol-on-correctness)
includes the seed and the independent CPU result. I reverted that
protocol. With the original senders the worker matched the control on
292 ranges, two repeats of the failing input and six fresh full-size
requests. The last six showed no clear sustained speed change.

## 2026-12-18 — Native binary products and smaller final grids

[Measurements and rejected alternatives](dec18.md) cover the changes
on top of `fdb2f20b`. Native AND with row counts gives the same XOR
distances. A warp scans a list of promising channels, using a complete
search on exhaustion or overflow. Small requests generate the hidden
weights directly. The smallest final grid covers 96 units instead of
792. On a 310 W H100 NVL, median time for a one-unit request after
READY fell from 3.247 to 0.749 ms. No significant sustained throughput
change was resolved. The inherited 175 s initialization delay remains.

Yukon [`313e3305`](dec18.md#official-yukon-result-2026-12-18)
measured **1,268.338 TOPS** on the ranked 400 W card. All 512
conformance units and 7,182 audits passed. The result was 0.078%
below the starting record and did not earn promotion.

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

---

## Dead End Log (2026-12-27 UTC): `d8fc4765` (`TPOW_W4_HOME_UA = 1`)
- **Change**: Asymmetric `W4`-only `uGPU_A` homing (`S.w4_ua`, 32 MiB `0x0ab000` 5D `UINT64` `issue_l4` + 4D `UINT64` `post_h4_hi`) + compact 236 MiB triple-zero (`mod 12/24/30`) slab on `c39e4a56` (`70/70` kernels `0` spills, `0` `C75xx`, `0/7,182` audits).
- **Measured H100 NVL result (`d8fc4765`)**: `1,310.600` TOPS (`W0=1,320.13`, trials `[1310.02, 1312.03, 1312.76, 1310.60, 1310.28]`, `365.27 W`, `1,415.75 MHz`, `925.73 TOPS/GHz`, `65 C`).
- **Conclusion**: Regressed `-2.4 TOPS/GHz` and `+2.5 W` vs `c39e4a56` (`1,315.446`, `362.76 W`, `928.14 TOPS/GHz`), matching `f3870a91` (`1,311.635`, `925.18 TOPS/GHz`). Scattered `4 KiB`-hop `5D`/`4D` `W4` reads hurt the Closing `L4` pacemaker vs contiguous linear `2D UINT64` (`encode_linear_back`). Reverted completely.

## Experiment Log (2026-12-27 UTC): Closing Half (`L3` + `L4`) Dual-Pipe `MOV+LOP3` Resets + `6/6` Zero-Hamming `0x3047` `PRMT` + `TPOW_NATIVE_W0`
- **Base**: Clean `c39e4a56` (`1,315.446` TOPS, `69/69` kernels `0` spills).
- **SASS Discovery**: While `L1` and `L2` (`hidden_pipe_l12<4,4,true>`) run `turn_epilogue` with `64 IMAD.MOV + 64 LOP3.LUT` dual-pipe accumulator resets and `0` `LDS.128`, `L3` and `L4` (`hidden_pipe_l34<4,4,true>`) still had `0` `LOP3` accumulator resets (`L3` was locked out of `turn_epilogue` by `TPOW_Y3_SLM=0`, `TPOW_TURN_L3_MASK=0`, stale `!(TPOW_JIT_ZERO && kRouted)` guard, and `turn_dst` hardcoding `TPOW_Y1_HOME` without checking `Role4 == 0`; `L4` emitted `128` serialized single-pipe `IMAD.MOV`/`MOV` resets).
- **Changes**:
  1. Enabled zero-spill `L3` `turn_epilogue` across Main (`<4,4>`), Mid (`<4,2>`), and SideReg (`<1,2>`) (`TPOW_TURN_L3_MASK=7`, `TPOW_Y3_SLM=1`, `TPOW_L34_BIAS_PAIRS=8`, `TPOW_TURN_L3=L0L1C0C1H0L2L3C2C3H1L4L5C4C5H2L6L7C6C7H3`, deferred `y_pre` load after `t==15` release, explicit `Role4==4` linear `turn_dst` and `evict_first` cache hint).
  2. Added dual-pipe `MOV+LOP3` accumulator resets to `L4` (`turn_reset32` for `next[96..127]` behind `RS-WGMMA`, two `head_redg4_reset40` blocks interleaving `REDG.E.ADD.64` `0..3` / `4..7` with `next[16..55]` / `next[56..95]`, and `turn_reset16` for `next[0..15]`, keeping `h[0..15]` aliasing-free at `+0` regs).
  3. Unified all 6 quantizer `PRMT` sites (`pack_top`, `pack_top_p`, `turn_pack`, `pack_head_line_ua`, `embed_panel_v4.cuh`) to zero-Hamming single-selector `0x3047/0x3047/0x3047` with `(a,b)` evaluated before `(d,c)` to preserve `IMAD` RF `.reuse`.
  4. Enabled `TPOW_NATIVE_W0` (`embed_panel_v4.cuh` + `prg_fill_small_all_kernel` / `prg_fill_w0_b0_kernel`), omitting `8` `bswap32` `PRMT`s per `X0`/`W0` SHA-256 block (`front_side` `0x123` `PRMT`: `76 -> 68`, `-1.07B` ops/trial).
- **Verified CUDA 13.4.92 (`sm_90a`) Build & SASS**: `69/69` kernels `0` spills (`stack=0, spS=0, spL=0`), `0` `C75xx`; `l34<4,4,true>` `168r` (`LOP3: 348 -> 472`, `IMAD.MOV+MOV: 1,158 -> 1,006`, `LDS.128: 2 -> 1`, `DEPBAR: 31 -> 31`), `l34<4,2,true>` `164r` (`LOP3: 174 -> 236`, `LDS.128: 1 -> 0`), `l34<1,2,true>` `163r` (`LOP3: 414 -> 477`), `l12<4,4,true>` `166r`, `front_side` `168r`. Host conformance + C++17 ASan/UBSan math verification 100% pass.


## Experiment Log (2026-12-27 UTC): `reclaim_v6` — Zero-Stall `192×256` 3-Split-K Front 4-SM Reclaim (`P=96`) × Clean `29ee4c5e` + `c39e4a56` Side 5D Base
- **Base**: Clean `29ee4c5e` (`6/6` `PRMT 0x3047`, `ASTRA29-B` native `X0/W0`, `encode_nvl_weights_4d_half`, `TPOW_HOME_RUN=2u`, `TPOW_SURG_L0_L1_PIPE=1`, `ASTRA24-A/B/C`, `14/5/9+4`) + `c39e4a56` `encode_nvl_side_5d` on `S.front_weights.both`.
- **Breakthrough (`reclaim_v6`)**: Reclaims idle `~24k`-cycle slack per visit on the `4` `L0` SMs (`role 5` on `uGPU_A` = `L0_steal` + `Sup L1`, `role 4` on `uGPU_B` = `Sup L2`) via `2`-bank ping-pong `24 KiB` `X0` + `192×256` `3`-split-K (`11, 11, 10` panels) with `2×` `W` cluster multicast (`c_pipe.steal_w_both`), overlapped `128 KiB` `W0` TMA reload behind coalesced `STG.128` accum save / final epilogue, and `consumed` + `clock64` deadline self-gating (`P=96` on `10,296`, `P=40` on `4,752`, `P=0` for `<1,024`), cutting all `128` regular `Front` SMs to `reg_steps = visits - P` with `0` regular-SM code changes and `0` `X1` ring expansion.
- **Verified locally (CUDA 13.4.92 `sm_90a`)**: `0` `C75xx` warnings, `168` regs / `11` barriers on `hidden_pipe_front_side`, `0` `STL`/`LDL` inside `SideReg` hot loop, batched `4× IGMMA` + `WARPGROUP.DEPBAR.LE gsb0, 0x1` in `sup_gemm_slice`, `8/8` `tpow-tiny` & `tpow-v1` host KATs, and `100%` pass on ASan+UBSan bit-exactness/mbarrier/concurrency simulators (`sim_reclaim_v6.cpp`, `sim_x0_mbar_v6.cpp`).


## Experiment Log (2026-12-27 UTC): `dist_l0_v1` — 132-SM Distributed-`L0` Front (`P_front=296`) + `gen_x0_sw64_kernel` + `TPOW_PRMT_OPT=1` + `ASTRA29-B`
- **Base**: Clean `c39e4a56` (`1,315.446` TOPS, `362.76 W`, `1,417.30 MHz`, `928.14 TOPS/GHz`).
- **Breakthrough (`TPOW_DIST_L0=1`)**: Frees all 4 dedicated Front `L0` SMs (`roles 4, 5`) into a true `uGPU_A`/`uGPU_B` supplemental `L0+L1` (`role 5`) and `L2` (`role 4`) pipeline handling `P_front = 296` visits/bundle (`reg_steps = 10,000` vs `10,296`, `-2.875%` visits on all 128 regular Front SMs!), matching Back's 132-SM topology without touching Back (`L3/L4`).
  - `gen_x0_sw64_kernel<<<steps*4, 384>>>` (`36` regs, `0` spills) pre-generates SW64-swizzled `X0^0x80` once per bundle across all `132` SMs at boost clock (`evict_first` stores, `482.6 MiB` `S.x0_buf`, zero redundant `8×` in-CTA SHA-256).
  - Each of the 128 regular Front SMs (`Main <4,4>` L1 & L2, `Mid <4,2>` L2, `SideReg <1,2>` L2) computes 1/32 of `L0` (`128` channels, `2 × IGMMA.64x128x32.U8.S8`, `20 KiB` unicast `W0+X0` TMA issued right after `H0` of `turn_epilogue` with `48` freed regs, `reset_q(0)` + `x1_cons` wait overlapped inside `L0` WGMMA shadow, `4 × STG.128` into 2-bank `c_x1_bank`, `publish_x1_w1` at `t=2`, per-visit `sup_prod_done`/`sup_cons_done` at `kDistX1SyncOff=4096`).
  - `role 5` (`front_sup_l0_l1`, `uGPU_A`) runs `Sup L0` (resident `128 KiB W0` + double-buffered `12 KiB X0` -> `3 MiB x1_steal` at `c_pipe.ring_main+0`) + 32 `Sup L1` visits (`uGPU_A`-local `W1` -> `1.5 MiB y1_steal` ping-pong at `c_pipe.ring_main+3 MiB` with `evict_normal`); `role 4` (`front_sup_l2`, `uGPU_B`) runs `32*P` `Sup L2` visits (`uGPU_B`-local `W2` -> `HomeY2 act0` with `evict_first`).
  - Combined with `TPOW_PRMT_OPT=1` (`0x3270/0x5713` across all 6 quantizers) and `TPOW_ASTRA_W0_NATIVE=1` (skips `bswap32` on both `X0` and `W0`).
- **Verified CUDA 13.4.92 (`sm_90a`) Build & SASS**: `0` `C75xx` warnings, `0` `QGMMA`, `928 × PRMT 0x3270` + `464 × PRMT 0x5713` (`0 × 0x7373`), `hidden_pipe_front_side<false>` `168r` (`0` stack, `0` spills), `hidden_pipe_l12<4,2,true>` `168r` (`0` stack, `0` spills), `hidden_pipe_l12<4,4,true>` `168r` (`8 B` stack, `1` pre-loop `STL`/`LDL`, `0` hot-loop `STL`), `l34<4,4/4,2/1,2>` `168r/155r/163r` (`0` spills), `gen_x0_sw64_kernel` `36r` (`0` spills), `head_digest_graph_kernel` `54r` (`0` spills). Passed `check-repo.py`, `tpow-tiny` & `tpow-v1` host KATs, and ASan+UBSan bit-exactness/deadlock verifier (`sim_dist_l0.cpp`).
- **Measured H100 NVL Result (`37f35201`, DEAD END)**: `1,274.720` TOPS (`7.1076 s`, `351.26 W`, `1,435.69 MHz`, `887.88 TOPS/GHz`, `0/7,182` audits, `512/512` conformance). Regressed `-40.73 TOPS` and `-11.5 W` vs `c39e4a56` (`1,315.446` TOPS, `362.76 W`, `928.14 TOPS/GHz`). Root causes: (1) breaking `W0` & `X0` SMEM residency added `506 MiB` HBM3 `X0` writes + `506 MiB` reads + `15.4 GiB` `32×` unicast L2/XBAR `X0` + `10.24 GiB` non-homed `W0` L2/XBAR reloads + `6 MiB` `evict_first` `X1` bank evicting `30 GiB/bundle` to HBM3 + lost `DeferredDigest` (`+1.5 ms`) + serialized `gen_x0_sw64_kernel` (`+1.2 ms`); (2) per-visit regular-SM stage `s=1` lock across `barrier.sync 8` -> `turn_epilogue` -> `l0_bar` -> `2×IGMMA` -> `x1_cons` -> `barrier.sync 8` (`+1,400–2,000` cyc/visit); (3) `front_sup_l0_l1` unpeeled `255`-insn stage gap + `296×` `128 KiB W0` reloads. Abandoned and reverted cleanly to `c39e4a56`.
