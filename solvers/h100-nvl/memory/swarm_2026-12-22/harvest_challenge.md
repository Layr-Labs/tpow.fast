# Challenge to plan.md

Labels: [official] = tsv/json; [node] = our h100-nvl-vm-1, from `memory/README.md`; [note-claim] = other solvers' text; [estimate] = mine.
I read the diffs and dry-ran the patches. I compiled and ran nothing. Scripts: `chk/an.py`, `chk/cold.py`, `chk/cc.py`.

## 1. Verdict

- **No candidate should be expected to cross 1,305.888.** I put P(one submission crosses) at **0.015** (range 0.003 to 0.05), against the plan's 0.04.
- I found no code incompatibility that kills A, B or B32. The candidates fail on size of gain, not on correctness.
- Two parts of the plan need fixing before any node time is spent:
  1. The placement test (step 4) pads in the wrong place and does not test what it claims.
  2. K=81 and ring placement are confounded in 36f3bc11, and the plan does not say so.
- **Build A first (36f3bc11 + slab), next to an unmodified 36f3bc11 built with the same toolchain.** Drop C. Use B32 on the node only.
- Treat the result as a new base for a future lever, not as a promotion candidate. A and B are close to resubmitting dadon's code, which the plan itself excludes as a strategy.

## 2. Fatal or blocking points

**F1. The expected mean is about 4.5 to 5.5 TOPS short.** All candidates share this.
- The best score is what chance predicts. The 78 package runs above 1293 have mean 1299.98 and sd 1.80. The expected maximum of 78 such draws is 1304.3, and the observed maximum is 1304.268 [official, my simulation].
- No package run had two of its five measured trials above 1305.888. Crossing needs three. 16 of 78 had exactly one. In all 16 it was the first measured trial of a cold start.

**F2. The placement neutraliser does not work as written.** Step 4 puts a dummy allocation "before the first cudaMalloc".
- That moves the weights and the ring together, so their relative offset stays the same.
- The probe that found the effect padded only before `S.pipe_ring` (`rpad`), or before `S.act[0]` (`pad`), both after the weights [node, README 1494-1496].
- As written, all three offsets would probably agree and a placement artefact would pass as a real gain.
- Fix: for trees without the slab, pad immediately before the `S.pipe_ring` allocation, at 0, 16 and 32 MiB. For slab trees, pad before the slab only as an invariance check.

**F3. K=81 moves the ring, so 36f3bc11's score cannot be credited to K.**
- `S.part` and `S.act` sit between the weights and the ring in allocation order, and both scale with K.
- Going from K=32 to K=81 shifts the ring by 38 MiB modulo 48 MiB [estimate; assumes consecutive 2 MiB-rounded addresses, not checked on the ranked host].
- On the node, a 32 MiB ring move alone was worth +4.46 on the frontier code and -6.10 on K=33.
- So the slab is not a neutral addition: it replaces the placement that produced 1304.27 with another one. It could lose as well as gain. "Safest" is true for correctness only.

**F4. C is not worth building.**
- Expected gain is 0.1 [plan]. The routed L34 kernel is at 166 of 168 registers [note-claim], and the author reports 4-byte spills in all eight arrangements tried before the prologue flag was added [note-claim].
- The prologue flag on its own scored 1298.969 (8438cf78) [official].
- I checked the slot logic by reading, including under dense returns. It looks sound: at step 15 the first commit is separate, `warpgroup_wait<1>` retires step 14, and the second return is skipped. The objection is value, not exactness.

**F5. The local compile check cannot validate any candidate.** `kAlternateWeight` needs CUDA 13 or later. The standing guardrail names the CUDA 12.8.1 Docker image, which would compile a different solver and pass. The spill and register gate must run on 13.4.92.

## 3. Overestimates

| claim in the plan | problem | my figure [estimate] |
|---|---|---|
| Expected true mean 1301.3 | Above the plan's own shrinkage range (1299.5 to 1301.1). It adds lever gains to a base already chosen for its score | 1300.0 to 1301.4 busy queue; 1301.5 to 1302.8 cold |
| Coalesced credit +0.8 | Includes 36f3bc11 itself. Without it the effect is +0.52 +/- 0.71 on score. Six of the seven carriers were cold; the only warm one, 40c29e61, scored 1296.994 | 0 to +0.5 |
| Slab +0.4 | The three slab runs average 1297.81 on trials 3-5, against 1297.04 for old-family runs; two of the three were cold and one was our bundled HEAD. Our README says the frontier was already out of the trough on the ranked host | 0, spread +/- 1.5 |
| K=81 +0.2 | One run, bundled with six other changes and confounded with placement | 0 to +0.5, unresolved |
| L4 refill + EARLY32 +0.2 | No score. The case for it is a TOPS/MHz comparison, a ratio that falls as the clock reading rises (r = -0.91, card_ours) | 0 |
| Total +4.0 | Mostly the +2.5 package, which is in every recent top run and already in the 1299.98 mean | about +3 over frontier code, +1 over the promoted score |
| Predictive SD 2.1 for every run | Warm package runs have a total sd of 1.37, code differences included, so 1.7 of pure noise is too wide for them | about 1.5 warm, 2.1 cold |

The package effect itself (+2.55 +/- 0.22) survives. Lowering the 1293 cut would add three package runs (1288.9, 1288.9, 1289.2) and 26 old-family runs, so the cut does not flatter the package.

## 4. Probability

I shrank 36f3bc11 toward the package mean, averaged over noise SDs from 0.7 to 1.35, and varied the credit gain (0 to 0.9), the other gains (0 to 0.4) and the extra noise of cold draws.

| condition | mean | P(> 1305.888) |
|---|---:|---:|
| busy queue | 1300.0 to 1301.6 | under 0.002 |
| cold start | 1301.5 to 1303.1 | 0.016 to 0.086 |
| 40% cold mixture | | 0.007 to 0.035 |

Cross-check from raw frequencies: a random cold package run crosses with probability 0.006, a warm one with about 1e-6 (normal tails, so rough).

One point in the plan's favour: 693ba1e5, 262ec355, 46d2683e, f39f874c and edd7e3dc all scored 1303.2 to 1303.5 from cold starts, and 36f3bc11 beat f39f874c on four of five trials (+0.56 on average). A cold rerun could therefore land near 1304 more often than the shrunk model says. It would still need about +1.6 on the median.

## 5. Compatibility checks

| check | result |
|---|---|
| Slab patches on 36f3bc11 and 07542bf2 | Apply cleanly. `L.w` and `S.pipe_ring` are never freed individually, so interior pointers are safe |
| Slab geometry | Each pass has its weight pair at 0-32 and the ring at 32-41 MiB modulo 48. Consistent with our node rule. The single-ring form itself was never run on our node |
| Half-return patch on 07542bf2 + slab | Applies cleanly |
| GPU memory at K=81 | 63.4 GiB of activations plus 2.0 GiB of partials, about 66.2 GiB. Fits in 94 GB, and in an 80 GB SXM card if nothing else is resident |
| Upper limit on K | `kBatchUnits * 2048` stays below 2^31 only up to K=82. 36f3bc11 allows K up to 96 with no assert for this. Do not raise K |
| Host RAM | Pinned digest buffers are about 16 MB each. No issue |
| CPU | 1.968 cores [official]. Within 2.0, but the smallest margin in this lineage. No candidate adds host work |
| Init time | 36f3bc11 passed the ranked run; the slab adds no work |
| B32 | `kPipeMovedL34` falls back to 2. The 16,384 host cap does not change which bundles are deferred at K=32 or K=81 for 2^22 units, compared with 65,536 |

## 6. Missed evidence

1. **Our node already ran K=81**: +2.41 Pure and +2.97 VNNI over the frontier code [node, README 1417]. K=82 read -3.75 and K=66 read -0.55. These sit inside the placement swing, so they show neither a gain nor a cliff. The plan calls 17efbef4 the only isolated K=81 test.
2. **The regular L3 side split was also measured on our node**: +3.45 VNNI and +3.93 Pure as `L34_SIDE_OPT` [node]. The control was the same badly placed one.
3. **The base-selection rule is mostly noise.** B needs a trials 3-5 mean "within 2 of 1302.6", but 1302.6 is itself a selected high. If 07542bf2 were exactly as good, with a true mean near 1300.5 and SD 1.5, it would fail that test about half the time [estimate]. A result between 2 and 3 TOPS lower has no rule at all.
4. **The calibration panel should include 36f3bc11 with padding directly before the ring.** That one test separates K from placement, and it is worth more than ranking A, B and B32.
5. **No new lever is proposed.** The gap needs +4 to +5 TOPS. Per the swarm synthesis, the only pool that large is data movement: about 200 TOPS between the bare loop and the solver on the node, never decomposed on the current pipeline. Re-running that ladder on the 36f3bc11 tree is a better use of node time than polishing this stack.

## 7. Recommended order

1. Build unmodified 36f3bc11 and A on CUDA 13.4.92. Check spills, registers and exactness.
2. On the node, run 36f3bc11 with ring padding of 0, 16 and 32 MiB, and A once per slab pad. If A matches the best padded 36f3bc11, keep the slab as insurance.
3. Add B32 + slab on the node to test K with placement fixed.
4. Read the pending scores of 07542bf2, 17efbef4 and 2a7a617b. Move to B only if the L4 change also shows no loss on the node.
5. Hold the ranked submission until a new lever shows about +4 at all paddings. If one is sent anyway, record it as a base check with P about 0.015.
