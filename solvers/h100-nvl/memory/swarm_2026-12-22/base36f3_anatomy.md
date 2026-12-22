# Base 36f3bc11: control binaries, node score and cycle anatomy

Agent base_anatomy, 2026-12-22. Everything is measured unless marked [estimate] or [inference].
Local copies: `<local-scratch>/swarm3/`. Remote: `R=<cluster>/tpow-swarm/base_anatomy`.

## Summary

1. The base is exact on SXM and beats the frontier control by **+3.19 TOPS (pure, 4/4 pairs)** and **+3.38 (vnni, 3/3 pairs)** on the NVL node. The vnni comparison has only 3 pairs.
2. That gain is not a cycle gain. Clock rose 0.22 % and TOPS 0.25 %. Cycles per tile match what the swarm measured on cc73dfe.
3. The L1||L2 phase runs at ~49,760 cycles per tile (+605 over the 49,156 pure loop). The L3||L4+head phase runs at ~50,430 (+1,270, of which 384 is the head's own tensor work).
4. The old "WG0 blocked in wait_empty" stall is **not a tensor-core loss** in this base: it accounts for ~7 idle cycles per tile. The old ~3,450-cycle L3 idle is gone.
5. The largest loss I located is the **L4 tile boundary**. After a tile's last big wgmma finishes, WG2 submits the next tile's first one ~1,070 cycles later. In L1, L2 and L3 that lag is about zero or negative.
   Removable: ~430-690 cycles per tile, about +5 to +9 TOPS at fixed clock, **about +3 to +4 at the power cap [estimate]**.

## 1. Sources, binaries, build

| Item | Path under R |
|---|---|
| Clean source to copy (tpow_solver.cu md5 4ce561d2a5f764f4fd6fc480cc534ede) | `base_src/` |
| Ranked build (sandboxed `tools/build-solver.sh`) | `bin/base_bwrap` |
| Same with VNNI forced, direct nvcc | `bin/base_vnni` |
| GPU-only build | `bin/base_pure` |
| Frontier controls (symlinks) | `bin/ctrl_6691c1d_{pure,vnni,bwrap}` |

Build: `cd R; sbatch build_base.sh <src_dir> <prefix> ["extra -D flags"]` (a100-1, no GPU, CUDA 13.4.92). With no extra flags it also runs the host test and the ranked build. Logs are `bin/<name>.log`.

    # ranked, from <cluster>/tpow-swarm/repo
    TPOW_BUILD_SANDBOX=required tools/build-solver.sh $SRC sm_90a $OUT
    # vnni; add -DTPOW_VNNI_SUFFIX=0 for pure
    nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Xptxas=-v -I repo/worker -I $SRC -I repo/third_party/cutlass/include \
      -I repo/third_party/cutlass/tools/util/include --expt-relaxed-constexpr -DTPOW_FORCE_VNNI=1 \
      $SWARM_ROOT/work/main_sm90a.o $SRC/tpow_solver.cu $SRC/amx.cpp \
      -L $CUDA_HOME/lib64 -lcublasLt -lcublas -lcuda -lcudart -lpthread -o $OUT
    # gate: C75x warnings, spill bytes, stack, max registers <= 168
    python3 gate.py bin/<name>.log

Gate: `base_pure` and `base_vnni` PASS (0 spills, 0 stack, 0 C75x, max 166 registers). `base_bwrap` built with 0 C75x warnings; its log has no `-v` output, so its spill count was not read directly.

| Kernel | Registers |
|---|---|
| l12 <4,4,front> / <4,2,front> / front_side | 158 / 158 / 162 |
| l12 <4,4> / <4,2> / <1,2> (not front) | 159 / 157 / 158 |
| l34 <4,4> / <4,2> / <1,2> | **166** / 154 / 160 |
| hidden<...> (tail grid) | 154-164 |
| embed / embed_panel_v4 | 166 / 162 |
| head_digest / par32_parc4 / bmma_dist / repack | 48 / 84 / 126 / 30 |

The L4 Main kernel has 2 registers of headroom under the 168 rule.

## 2. Exactness (SXM, job 12945, `R/logs/exact_12945.log`)

- `verify_exact_ext.py`: 12/12 PASS for each of base_pure, base_vnni, base_bwrap.
- Full 2^22 run, 2 repetitions each: 0 differing units against `ctrl_6691c1d_pure`; 58/58 slices of 16 units equal to tpow-kat; exit 0; no trailing bytes.
- No failures.

## 3. Base against frontier control (NVL node, soaked 67-69 C, ABBA)

| | pure (job 12948, 4 pairs) | vnni (job 12949, 3 pairs) |
|---|---|---|
| Pair deltas, TOPS | +2.99 +4.13 +2.01 +3.64 | +3.65 +5.10 +1.41 |
| Mean / median | **+3.19** / +3.32 | **+3.38** / +3.65 |
| Median TOPS, control to base | 1,285.85 to 1,289.26 | 1,288.81 to 1,291.18 |
| Reported SM clock | +2.90 MHz | +3.00 MHz |
| Board power | 394.2 W (-0.04) | +0.04 W |
| CPU cores, max | 0.01 | control 1.953, base 1.967 (limit 1.98) |
| GPU memory, control to base | 27,815 to 67,841 MiB | same |

- Consistent with the ranked host's +2.5 to +3.5.
- `ctrl_6691c1d_bwrap` and `base_bwrap` were not timed on the NVL node.
- CPU use is 0.013 cores under the 1.98 limit: do not add host work.
- Logs: `R/logs/abba_12948.log`, `R/logs/abba_12949.log`.

## 4. Cycle anatomy (NVL node, job 12993, 66-67 C)

Traces `R/traces/12993/`, log `R/logs/anat_12993.log`. All instrumented runs gave the same digest hash as the base.

### 4.1 Phases, from the near-free kernel log (`anat_s0`, two runs)

The `anat_s0` runs scored 1,291.6 and 1,289.3 TOPS, against 1,293.8 and 1,289.0 for base runs in the same job.

| | L1\|\|L2 | L3\|\|L4+head |
|---|---|---|
| Steps per full bundle (81 grids) | 21,384 (264 per grid) | 20,741 (256 per grid + 5) |
| True SM clock (cycle counter / wall time) | 1,234 MHz | 1,227 MHz |
| Cycles per tile, mean of 4 bundles, run 1 / run 2 | 49,740 / 49,783 | 50,434 / 50,423 |
| Excess over 49,156 | **~605 (1.2 %)** | **~1,272 (2.6 %)**, 384 of it head tensor work |
| Share of the run | 50.1 % | 49.5 % |
| cc73dfe, from repo notes, other instrument | 49,692 | 50,485 |

The true clock is ~0.92 of what nvidia-smi reports (~1,331 MHz). Use the cycle counter for cycle budgets.

### 4.2 Where a tile loses time (light marks: submit and complete only)

"Loss" is the period minus 49,152. "Boundary lag" is WG2's next-tile t0 submit minus WG0's t15 completion, the last big wgmma of the tile.

| Layer (Main, diagonal rank 1) | Period | Loss | Queue empty | One batch queued | Boundary lag |
|---|---|---|---|---|---|
| L1 | 49,614 | 462 | 46 | 5,235 | +9 |
| L2 | 49,698 | 546 | 2 | 4,842 | -203 |
| L3 | 50,217 | 1,065 | 117 | 5,803 | -337 |
| **L4 + head** | 50,518 | 1,366 (982 without head) | **343** | 1,770 | **+1,072** |

- In every layer the loss sits at the tile boundary (t14, t15, t0, t1). Middle stages alternate about +600/-600 and cancel.
- Most loss is not an empty queue; the tensor core is occupied but slow. A single-CTA test gives one part of the cause: 146 cycles per wgmma when one warpgroup submits only after its previous batch completes, 128 when a second batch is queued (SXM, source `wgtp/wgtp.cu`). For L4 this explains only part: ~420 of its cycles remain unattributed.
- L3 follows L4 through the credits, so its loss is not independent.

### 4.3 L4 boundary timeline (full marks, cycles after WG2 finishes t15)

| Event | WG2 | WG1 | WG0 |
|---|---|---|---|
| t15 complete | 0 | 1,050 | 2,131 |
| Quantisation done | 1,762 | 2,483 | 3,191 |
| W5 wait done, head wgmma submitted | 1,912 | 2,707 | 3,321 |
| Head wgmma complete | 2,393 | 3,162 | 3,685 |
| Reductions sent | 3,073 | 3,662 | 4,189 |
| **Next tile t0 submitted** | **3,811** | 4,409 | 5,096 |

From 2,131 to 3,811 the tensor core has at most the three small head batches to run, submitted one at a time. Full marks stretch this window; the light trace gives 1,072 cycles.

### 4.4 Per-warpgroup breakdown (full marks)

Elapsed cycles per tile. Warpgroups overlap, so these are **not additive losses**. Each mark adds overhead; full marks lengthened the traced L34 bundle by ~900 cycles per tile (s13) or ~340 (s3).

| WG0 / WG1 / WG2 | L1 | L2 | L3 | L4 |
|---|---|---|---|---|
| Wait for free stage slot (WG0 only) | 3,605 | 3,144 | 4,140 | 3,447 |
| TMA issue (WG0 only) | 3,293 | 2,878 | 3,084 | 3,680 |
| Wait for loaded data | 2,041 / 5,769 / 17,347 | 2,004 / 4,623 / 18,371 | 2,081 / 6,415 / 18,436 | 2,134 / 4,227 / 16,400 |
| Credits and publish | 4,732 / 1,214 / 3,890 | 3,724 / 948 / 896 | 1,638 / 810 / 3,332 | 2,493 / 1,298 / 1,415 |
| Epilogue (L4: quant to reductions) | 1,123 / 1,249 / 1,255 | 1,102 / 1,163 / 1,773 | 1,324 / 1,582 / 1,856 | 1,783 / 2,157 / 2,843 |
| **Tensor core idle, same trace** | 200 | 360 | 480 | 622 |

What the idle cycles were waiting on:
- L4 (622): head wait for W5 348 (WG1 214, WG0 127, WG2 7); head quantisation 135 (WG1 102, WG0 33); WG2 t0 data wait 107.
- L3 (480): WG2 t0 data wait 288; slot, issue and data waits in mid-tile ~128.
- L2 (360): WG2 t0 data wait 268, loop 54. L1 (200): WG0 t15 ~117, WG2 t0 ~83.
- WG2's long "wait for data" is mostly pipelining behind other warpgroups, not loss.

### 4.5 The two old stalls

- **WG0 blocked in wait_empty.** The order in the code is unchanged: `issue_l4(iter, t+1)` still runs before stage t's wgmma. But only ~7 idle cycles per tile in L4 come from WG0's mid-tile waits. WG0 finishing t15 ~2,150 cycles after WG2 is the normal three-way rotation (2 x 1,024), not a delay. Reordering the issue alone should gain close to nothing [inference].
- **L3 idling ~3,450 cycles.** Gone. L3 WG0 now spends 923 cycles in the t14 block that holds the credit wait (mark overhead included), and L3's whole loss is 1,065.

### 4.6 Startup, bundle boundaries, tail (7,008 ms run)

| Item | Time |
|---|---|
| Start to model ready | 3.25 ms |
| Kernel gaps across the four full bundles | 0.12 ms in total |
| Admission of all 132 CTAs | ~2-5 us per kernel |
| Mean CTA idle at kernel end | ~26 us (L12), ~230-275 us (L34) |
| Before the 6-grid bundle's L12 | 2.0 ms |
| Tail grid: L1/L2, then L3/L4 and digest | 10.3 + 10.6 ms |

The tail grid costs about what one grid costs in the pipeline (~21 ms), so it is not waste. Real overhead is ~5 ms, worth at most ~1 TOPS [estimate].

## 5. The single largest removable loss

**Where:** `base_src/tpow_solver.cu`, L4 tile boundary in `hidden_pipe_l34<4,4>`:
- `TPOW_L4_STAGE_INLINE(15u, false)` (line 2943; macro at 2794),
- the call to `head_epilogue_wg_opt` (line 2957; body from ~1051),
- then the next tile's t0 submission.

**Mechanism:** WG2 must finish quantisation (~1,530), the W5 wait (~150), its head wgmma (~480), the stage release (~160), 16 reductions (~520) and the loop top (~740) before it submits the next t0. L1-L3 only have a store there.

**Size:** 430-690 cycles per tile.
- Low end: untraced L4 loss without head (893) minus L1's loss (462).
- High end: the 1,072-cycle lag minus 384 cycles of head work.
- At fixed clock: +5.4 to +8.7 TOPS [estimate]. At the cap, about half: **+2.7 to +4.4 TOPS** [estimate]. L3 must keep up; its unconstrained speed was not measured.

**Directions, none tested:**
1. Submit WG2's next t0 before its reductions; that block and the loop top are ~1,260 cycles of the chain. It keeps `h[16]` live across the submission, and the kernel is already at 166 registers.
2. Shorten WG2's quantisation: ~1,530 cycles against ~785 for WG0 with the same code. The reason is unknown.
3. Issue the W5 load earlier: the wait accounts for ~348 idle cycles under full marks. It is now issued at t15 after `warpgroup_wait<1>` and barrier 3, because it reuses a stage-1 buffer.

**Second candidate, not measured:** in L1||L2, 4 of the 132 SMs run the embed producer, so the phase takes 264 steps per grid instead of 256 (3 % of the phase). I did not measure how busy those SMs are. The input generator is off limits; only the placement of its work could change.

## 6. Re-measuring a candidate

`TPOW_ANAT` is macro-gated and emits nothing when undefined or 0. Patch: `anat/anat.patch`; the patcher uses exact text anchors and stops if one is missing.

    cd $R; cp -r <cand_src> X; python3 patch_anat.py X/tpow_solver.cu
    srun -p interactive -w a100-1 --gpus=0 --cpus-per-task=32 env SRC=$R/X P=cand bash sets.sh '0'
    srun ... env SRC=$R/X P=cand TAG=_l2 X='-DTPOW_ANAT_LEAN=2' bash sets.sh '13 3'
    sbatch anat_job.sh 68 base_pure base_pure cand_s0:1:0 cand_s13_l2:1:0 cand_s3_l2:1:0 base_pure

| Build | Use | Read with |
|---|---|---|
| `_s0` | True clock, cycles per tile, gaps | `budget.py`, `an.py` |
| `_s13_l2` (L1, L2, L4, head), `_s3_l2` (L1, L2, L3) | Loss by stage, queue depth, boundary lag | `occ.py` |
| `_s13`, `_s3` (no TAG, no X) | Waits per warpgroup | `an.py`, `stagewait.py`, `bnd.py` |

- Judge a boundary fix by L4's boundary lag in `occ.py` (now +1,072) and L34 cycles per tile in `budget.py` (now ~50,430), then by ABBA on the uninstrumented build.
- Arguments of `anat_job.sh`: soak temperature, control, then `name[:bundle:0]`. The scripts need numpy.
- `anat_s0` passes the gate. `anat_s13_l2` spills 8 bytes and `anat_s13`/`anat_s3` spill 16/124; never use instrumented builds for scores.

## 7. Limits

- Tile marks cover one thread per warpgroup, the last 512 tiles of one bundle, and diagonal ranks of two clusters. The light tables use rank 1 only.
- The light L4 trace itself runs ~90 cycles per tile slower than the untraced phase average.
- Side CTAs, including the embed producer, were not traced per tile.
- NVL time used: 9.4 of 25 minutes (jobs 12948, 12949, 12993: 3:35 + 3:12 + 2:36).
