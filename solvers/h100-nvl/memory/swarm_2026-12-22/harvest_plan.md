# Plan: build most likely to exceed 1,305.888 TOPS on the ranked h100-nvl host

Labels: [official] = tsv/json; [note-claim] = other solvers' text, unverified; [node] = our h100-nvl-vm-1; [estimate] = mine.
Scripts: `sel_reg.py`, `sel_reg2.py`, `sel_feat.json`. Patches: `cands/`. Nothing was compiled or run on a GPU for this plan.

## 1. Answer

- **The best stack does not reach the bar on expectation.** It is worth about 1,301.3 +/- 1.3 (true mean, busy queue) [estimate]. The bar needs about 1,305.9, so roughly 4.5 TOPS are missing.
- P(one submission crosses) is about **0.04** (range 0.01 to 0.10): about 0.01-0.02 from a busy queue, 0.05-0.06 after an idle queue.
- Base: **36f3bc11** (1304.268 [official]), or 07542bf2 (same code, L4 refill restored) if it scores at least as well. It already contains nearly every lever with live support.
- The only thing worth adding from us is the weight/ring slab, in 0x471's single-ring form. Our HEAD is not a useful base.
- Crossing by repeated submission of this stack would be a lucky draw, not a 0.5% improvement. A real crossing needs a new lever of about +4 to +5 TOPS; none of the six cards contains one.

## 2. Pooled evidence [official scores, my regressions]

207 post-frontier runs above 1293, five trials each. "Cold" = trial 1 more than 3.5 TOPS above the mean of trials 3-5. "Late" = mean of trials 3-5.
Package = overlapped Y3 epoch ring + alternating W issuers + regular L3 split.

| group | n | score | sd | late |
|---|---:|---:|---:|---:|
| neither ring nor alternating W | 112 | 1297.04 | 1.27 | 1297.04 |
| ring only | 11 | 1297.68 | 1.76 | 1297.43 |
| alternating W only | 6 | 1297.11 | 1.95 | 1296.73 |
| full package | 78 | 1299.98 | 1.80 | 1299.60 |
| package, warm | 47 | 1299.34 | 1.37 | 1299.48 |
| package, cold | 31 | 1300.95 | 1.97 | 1299.80 |
| package + coalesced Y3 credit | 5 | 1302.19 | 1.83 | 1300.85 (all 5 cold) |

Regression with a cold term:

| term | on score | on late |
|---|---:|---:|
| package | +2.55 +/- 0.22 | +2.51 +/- 0.23 |
| cold start | +1.30 +/- 0.25 | +0.15 +/- 0.26 |
| coalesced credit (Y1 or Y3) | +1.04 +/- 0.59 | +0.93 +/- 0.63 |
| 4x2 XOR / dense 4x4 returns | +0.54 +/- 0.36 | +0.40 +/- 0.39 |
| K > 33 | +0.23 +/- 0.52 | +0.02 +/- 0.56 |

The package gain also holds inside the window after 16:00 UTC (+2.49 +/- 0.44), so it is not host drift. It is still observational: author and code maturity are confounded with it. Runs at or below 1293 are excluded, so these figures describe ports that worked.

**How good is 36f3bc11 really?** The warm-equivalent spread inside the package is 1.63 TOPS, about the size of run-to-run noise. Shrinking its score accordingly gives 1299.5 to 1301.1 (noise SD 1.7 to 1.2). Its 1304.27 is the maximum of 78 draws and a cold start.

## 3. Merged lever table

| lever (names used) | lineages | live evidence | gain [estimate] | in 36f3bc11 |
|---|---|---|---:|---|
| Package: Y3 ring + alternating W + regular L3 | all | 78 vs 112 runs; only clear effect | +2.5 | yes |
| Coalesced credit (publish_y3, publish_y1, publish_y_w8, publish_regular) | dadon, 0x471, akki, vitsalis | +0.9 to +1.0 +/- 0.6; direct pair 693ba1e5 -> f39f874c is -0.05 | +0.8 | yes, Y1 and Y3 |
| 4x2 XOR peers, dense 4x4 return | LotorSec, dadon, 0x471 | +0.4 to +0.5 +/- 0.4; pairs +0.8, +2.2, -4.9 | +0.3 | yes |
| Slab / plane layout | ours, 0x471 | da3422cb 1299.70 (cold, late 1298.53), 6d236bba 1298.27, e6cfeca1 1297.47 | +0.4 | **no** |
| Large K | dadon, ours, 0x471, akki, dumbjack | K=36 1296.34; K=38 1296.0-1300.2; K=55 1298.45; K=80 1295.98; K=81 1304.27 | +0.2 | yes, 81 |
| L4 refill4 on + EARLY32 | dadon | none yet (07542bf2 validating); earlier package runs had refill4 on | +0.1 | no |
| Route tables, stepped descriptor, RED_EF=0 | dadon | 4589ab0d 1299.32; 36f3bc11 | +0.1 | yes |
| Persistent weight ordering, any variant | dadon, 0x471, Rian-T, vitsalis | no ordering between variants | 0 to +0.3 | yes |
| Host VNNI engine | dadon, noahljungberg, akki | +0.35 (host-only pair); CPU supplies about 0.9 TOPS in total | +0.05 | yes |
| L4 half return | 0x471 | 8afe62a6 1302.33 vs 8438cf78 1298.97, but parent 693ba1e5 1303.31 | +0.1 | no |
| Y3 overlap width | 0x471, dadon, others | 4, 6, 8, 10, 12 indistinguishable; 14 = 1289.2 | 0 | 6 |

Gains overlap and must not be read as independent. The sum is about +4.5; I use **+4.0** over the frontier code's level (about 1,297.4) after shrinkage. That is only about +2 over the promoted 1,299.391, which was itself a lucky draw.

## 4. Base

36f3bc11, for three reasons:
1. It contains the package, both credits, both cheap returns, the route tables and the 16,384 host cap.
2. Our other HEAD levers collide with it (dual self-clearing counter banks, K=33 paging, ALIAS_MM, LATE_WAIT) and none has ranked evidence.
3. Starting from HEAD instead means 11 conflict hunks for the package alone (LotorSec card).

Fallback base: f39f874c (1303.254, K=32) or its K=81 child 17efbef4. The da3422cb slab patch applies to both unchanged (checked with `git apply --check`).

**Compiler trap.** `kAlternateWeight`, and through it `kDenseReturn` and `kAltMid`, is `__CUDACC_VER_MAJOR__ >= 13`. A CUDA 12.8 build (the Mac Docker image) silently compiles a different solver. Judge registers, spills and speed only on CUDA 13.4.92, which the node has.

## 5. Candidates

Take the trees from `refs/harvest/<id8>:solvers/h100-nvl`, never by merging into HEAD. Replace `memory/` with our own notes and credit dadon, 0x471 and LotorSec in the submission note and dependencies.

| | recipe | role |
|---|---|---|
| A | 36f3bc11 + `cands/slab_on_36f3bc11.patch` | Safest. Host allocation only, no kernel change on the best-scoring code |
| B32 | 07542bf2 + `cands/slab_on_07542bf2.patch`, `TPOW_LAYER_BATCH_K` 81 -> 32 in schedule.cuh | Hedge if K=81 is not real. 75+ package runs used K=32; CPU 1.956 not 1.968 cores |
| B | 07542bf2 + `cands/slab_on_07542bf2.patch` | Primary, if 07542bf2 scores no worse than about 1301 |
| C | B + `cands/halfreturn_8afe62a6.patch` | Most aggressive. Changes L4 slot return; the L34 routed kernel is already at 166 of 168 registers [note-claim] |

Compatibility checked by reading and by dry-run patching:
- The slab moves W1/W2 to +0/+16 MiB, one 9 MiB ring to +32, W3/W4 to +48/+64 of one 80 MiB allocation. `S.pipe_sync` and `S.pipe_y3_sync` stay separate. The 6-band Y3 ring stays inside `ring_main`. No device code changes.
- Our own dual-ring slab is not needed: it would touch PipeCtx and `hidden_pipe_l34`.
- The half-return patch (prologue flag + early release, 693ba1e5 -> 8afe62a6) applies cleanly to B. Clean application is not proof of correct barrier counts under dense returns.
- B32 also restores `kPipeMovedL34` to 2 automatically.

**Order.** Wait for 07542bf2, 17efbef4 and 2a7a617b. 17efbef4 is the only isolated K=81 test (against f39f874c 1303.254).

| result (use trials 3-5, not the headline) | action |
|---|---|
| 07542bf2 late mean within 2 of 1302.6, or higher | submit B |
| 07542bf2 more than 3 lower | submit A |
| 17efbef4 and 07542bf2 both below about 1299 | submit B32 |

One run has SD about 1.7, so these are weak tie-breakers.

## 6. Node test plan

Node facts: soaked pairs of the same binary differ by a median 0.41, p90 0.96 TOPS. It failed to predict ranked results for K=36 (+4.3 node, about -1 live) and e6cfeca1 (+3.9 node, about 0 live). Moving only the ring gave the untouched frontier +4.46 there.

1. **Build gate** (CUDA 13.4.92, ranked flags): 0 stack, 0 local bytes, at most 168 registers in every kernel, no serialisation warning. C fails here first if it fails.
2. **Exactness gate** (SXM): `eval_c71_v2.py verify`, `verify_exact_ext.py` against tpow-kat, a full 2^22 digest hash, plus cases for K=81: n just above and below 81, 162 and 163 grids, random first_unit up to 2^40, and a forced admission failure. The 28 GiB VRAM assert in `vram_and_sha22.py` is an old policy; raise it to 80 GiB. Always use `timeout`.
3. **Calibration panel, before trusting any candidate number.** Run binaries whose ranked level is known, two soaked ABBA pairs each against the frontier control:

| binary | ranked level relative to frontier code |
|---|---:|
| f39f874c or 9e74cfee | about +2.5 (package mean) |
| 36f3bc11 | +2 to +4 |
| c59ad684 (14 bands) | about -8 |
| 46b8702b | about -8.5 |
| 5d5e95a6 (SAT=0) | about -2.3 |
| b51ad594 (K=36) | about -1 |
| e6cfeca1 (our HEAD) | about 0 |

   Pass: the three clear losers rank last, the package reads +1 to +4, and K=36 and HEAD read within 1.5 of zero. If K=36 and HEAD still read about +4, the node cannot judge K or placement; then use it only for exactness and to veto regressions.
4. **Neutralise placement.** Run every arm, control included, with a dummy allocation of 0, 16 and 32 MiB before the first `cudaMalloc` (test builds only). Use the mean over the three offsets, and require the same sign in all three. A gain at one offset only is a placement artefact and is rejected.
5. **ABBA** at 69 C soak, control = 36f3bc11 (not the frontier): A, B, B32, C, at least 4 pairs per offset. That gives a standard error of about 0.2-0.3 TOPS.
   - Reject any candidate below -0.5.
   - Count a win only above +1.0 with the same sign at all offsets.
   - Slab: expect about 0 averaged over offsets, with a smaller spread between offsets. The spread is the result that matters.
   - B vs B32 is advisory only: the VM's paging and driver (595.91.07 vs 595.112.07) may treat 66 GiB differently.
6. **Ranked-form check** of the winner: `tpow-bench`, 2^22 units, 2 warm-up + 5 trials, 55 C gate. Require CPU at or below 1.98 cores (36f3bc11 used 1.968) and init well inside 30 s.
7. **After a ranked run**, compare the mean of trials 3-5 with 1299.5 (package) and 1302.6 (36f3bc11). Do not call a lever proven or disproven on one score.

Send to the ranked host only if gates 1, 2 and 6 pass and step 5 shows no regression. A node gain is not required, because the live evidence is stronger than the node's.

## 7. Probability

Predictive SD = sqrt(1.3^2 belief + 1.7^2 noise) = 2.1.

| condition | mean | P(> 1305.888) |
|---|---:|---:|
| busy queue | 1301.3 | 0.016 |
| after an idle queue (+1.3) | 1302.6 | 0.06 |
| mixture, 40% cold as in the package runs | | 0.035 |

I report 0.04 to allow for fat tails and for 36f3bc11 being better than its shrunk value. Cross-check: 0 of 78 package runs crossed, best 1304.27.

The cold-start bonus comes from the runner's temperature, not the solver. Do not lengthen init to cool the board (the organisers already shortened init to stop that), and do not present a cold-start crossing as a code gain.

## 8. Excluded

| item | reason |
|---|---|
| Our HEAD as base, K=33/33P, LG0_PIPE, ALIAS_MM, LATE_WAIT, PIPE_GRAPH_SYNC=2 | 1297.47 live, about 0 over frontier code; collide with 36f3bc11 |
| USE_SAT=0 | 5d5e95a6 1294.88, about -2.3 |
| Producer-side proxy fences | five runs, none positive |
| Suspend hint on refill wait | three of four pairs negative |
| Activation/weight pointer hoists in the routed opening | -1.3 to -3.0 in pairs |
| Overlap on Y1, 14-band Y3, dumbjack-style partial ring ports | 1292.2; 1289.2; 1228-1286 |
| L4 issue deferral | 7f8f9354 1253.98 (nearest live relative); 21b5c7ee 1241.09 |
| DSMEM S.part reduction, L3/L4 slack offload, 3-way stagger | 1279.7-1286.2 |
| Accumulator resets through matrix or bias loads, constant-cache refills | 1288.2-1289.6 |
| LDS.128 bias packing | -2.65 in the clean pair |
| Longer weight-ordering searches | 1281.0, 1288.9 |
| Host layout search in init | about 0.1 TOPS possible; long init also cools the board |
| K=36, 38, 55 | no live gain; only K=81 is kept, as part of its tree |

## 9. What this plan cannot tell

- No lever inside the package is separated from the others.
- All five Y3-credit runs were cold starts; their late mean (+1.3 over other package runs) rests on n=5.
- The slab estimate rests on three bundled or cold runs. It is mostly insurance: it fixes the ring's position relative to the weights when allocation sizes change (K=81).
- Three relevant submissions were still unscored at the snapshot.
