# Harvest: what to add to c526d140 (agent harvest5, 2026-12-22)

Data: ranked runs created 2026-12-21 16:00 to 2026-12-22 08:42 UTC (213 submissions, 203 scored and used). Nothing was compiled or run.
Labels: [ranked] = official trial times; [claim] = another team's note, not checked; [ours] = our notes; [estimate] = mine.
"Late" = TOPS from the mean of trials 3-5. W = warm start (first warm-up >= 6.91 s), c = below that.

## Answer

- **c526d140 is the best tree by steady state, and luck alone is an unlikely explanation.** Late 1303.14 (W); its sibling 2bb2ec78 is 1302.74. The best other warm run is 1301.65 (faa2f2a4), out of 101 warm runs above 1297 (mean 1299.56, SD 1.13). Its slowest trial of 3-5 (1302.82) beats the slowest late trial of every other run; the next best outside AbdelStark is 1301.58.
- Limits: two runs, not identical code, and picked because they scored high. My shrunk level is about 1302 to 1302.5 [estimate].
- **36f3bc11, the highest score (1304.27), was partly lucky.** It was a cool start. Its near-neutral warm descendants average 1300.3.
- **No other team has published a lever with a large proven gain that c526d140 lacks.** The seven below add up to perhaps +1 TOPS [estimate], less than one ranked run can resolve. They do not close the gap to 1305.888.
- Cheapest first tests: L7 and L4, which are small patches already written against c526d140. L3 has the best statistical support but needs a hand port.

## What c526d140 already contains (checked in code)

- From 36f3bc11: Y3 ring, alternating W issuers, regular L3 split, 4x2 XOR and dense 4x4 returns, constant route masks, one lead grid, zero-LDS L4.
- K=65, 8 KiB L4 X repair, supplemental serpentine W reuse, MODE 3 permutation.
- 64-bit paired head reductions with head start 0x42c000 and evict-first.
- One warp-8 credit per strip (`publish_y_w8`, BRAUNI) for Y1 and Y3.
- **One shared counter for Y1 publication and return** (`y1_epoch_wait`). This covers 0x471's 96840cd8 / f1d8a83b idea, so that is not a lever here.
- Its own parts: W1/W2 5D placement, 10-band Y1 ring, 12-band Y3, crossed H4 seam (barriers 9 and 10, split t=15), embed digest evict-first and sleeping producer wait, 6x64 VNNI.

## Levers it lacks, ranked

Gains are my estimates for c526d140, not measurements.

| # | Lever | Source | Ranked evidence | Gain | Effort | Patch |
|---|---|---|---|---:|---|---|
| 1 | L7 relaxed polling, one acquire fence after success | dadon 15c4e238 | e48d78e8 1300.46 W -> 15c4e238 1301.03 W (+0.57, one pair, bundled with a single Y3 publish). Against: 59b25e5d 1302.42 c -> ab6529ec 1300.37 W, also bundled | +0.2 | small | applies |
| 2 | L4 group W strips, four per 4 MiB | LotorSec faa2f2a4, dadon 9377f0d6, 0x471 1169ef83 | LotorSec with 1301.29 (n=2 W), without 1300.30 (n=2 W). dadon with 1300.60 (n=3), without 1300.93 (n=5). 0x471 1300.86 c | +0.2 | small | applies |
| 3 | L3 precomputed route byte offsets | dadon e48d78e8 and descendants | Family 1300.77 (n=9 W, SD 0.34) vs neutral 36f3bc11 children 1300.28 (n=7 W): +0.49, se 0.22. Mostly bundled with L7 | +0.3 | medium | source |
| 4 | L1 5D placement for W3/W4 as well | 0x471 22f1a3f6 | eedce737 1297.28 c -> 22f1a3f6 1301.93 c (+4.65, one pair, no warm run) | 0 to +0.7 | medium | source |
| 5 | L2 pipelined last grid, graphs for the short bundle, fused setup hashing | dadon 59b25e5d | No isolated pair. 59b25e5d 1302.42 c, ab6529ec 1300.37 W | +0.15 to +0.3 | medium | source |
| 6 | L5 L4 bias preload 6 -> 8 pairs | 36f3bc11, 53523dd4 have 8 | None | 0 to +0.1 | constant | applies |
| 7 | L6 tighter CPU pacing | dumbjack 4b7d62fb, dfc8b4ba | Warm pairs +1.90, +1.11, -1.24 | <= +0.1 | constant | applies |

Notes per lever:

- **L7.** Changes `y3_epoch_wait`, `y1_epoch_wait` and `pipe_wait_ge` only. The claim is fewer L1 invalidations per poll. Our notes have no measurement of it.
- **L4.** The front kernels use the 5D layout, so only L3/L4, the prefilled L1/L2 kernels and the last grid change. A host check of the address map found no collision and every panel contiguous. Do not combine with L1, which replaces the same W3/W4 loads. A related variant that pairs both panels of a step, af018aa0, was bad (1297.46 c).
- **L3.** The head-start part of the source diff is already in c526d140. Our notes list pointer hoists in the routed opening as -1.3 to -3.0, but that was LotorSec's variant. L34 Main is at 163 of 168 registers.
- **L1.** AbdelStark reports W1..W4 placement as rejected on his own NVL (-0.009%) [claim]. The front-only step, eedce737, scored 1297.28 c, so **the ranked host has not independently confirmed the placement idea at all**. The port also needs a second descriptor: `post_h4_hi` loads W4 in 16 KiB halves, which would be a {128,32,2,2,1} box.
- **L2.** The saving is at the end of the trial, 0.8 to 1.5 ms [claim]; 1 ms is 0.19 TOPS. In c526d140 the last partial grid still runs the four layers one after another (`run_bundle_direct`, `has_tail`). The new path calls the Front kernel with an arbitrary step count, so its 10-band Y1 counters and early credit must be rechecked for that case.
- **L5.** AbdelStark lists it as his next step. On our node 10 pairs gave +0.80 TOPS (2/2) but more power, and was rejected [ours, README 1473].
- **L6.** The CPU supplies about 0.9 TOPS in total [ours], so the +/-1 swings are noise. Our notes found no gain from a tighter target (README 817).

## Rejected

| Idea | Why |
|---|---|
| `TPOW_SIDE_2X1` (dadon, dumbjack, vitsalis) | 1299.89 (n=10 W) vs its parent family 1300.77 (n=9 W): -0.88, se 0.31. Ours: -9.6 (README 841) |
| `TPOW_RED_EF=0` | dadon +1.88 in one warm pair, but AbdelStark's ablation says -0.46% [claim] |
| Normal L2 priority on supplemental Y3 | cc1e6230 1300.21 W, inside its family's range |
| K = 54, 64, 78, 80, 81, 108 | 1298.57, 1298.46, 1296.96, 1300.22, 1302.59 (cool), 1295.70; no gain over 65 |
| Y3 overlap 6, 8, 10 or 12 | No consistent order |
| LDS.128 bias packing, accumulator reset variants, opening-credit rewrites | 1288.8 to 1297.5 |
| Other channel orderings (vitsalis, dumbjack) | None better than MODE 3 |
| akki-rock05 fences and suspend hints; spariev; Rian-T; noahljungberg | At or below the parent, or already in the tree |

Our own weight split and head hold (fc442189, 1301.03 W) are left out because they are not another team's work.

## AbdelStark's own sequence

| Run | Score | Late | Main change |
|---|---:|---:|---|
| 15ad33b1 | 1291.27 | 1291.12 W | Finish previous bundle on the input producer |
| 1b1a026a | 1297.99 | 1298.21 W | L1 starts after half the input channels |
| d39d7db9 | 1300.21 | 1298.97 c | 12-band Y3 reuse |
| 2bb2ec78 | 1302.39 | 1302.74 c (6.908 s, borderline) | Large bundle: 36f3bc11 parts, 5D W1/W2, H4 seam, 10-band Y1, K=65, VNNI |
| c526d140 | 1302.92 | 1303.14 W | 64-bit paired head reductions only (3 files, 95 changed lines) |

- The ranked runs do not separate the parts: the +3.8 from d39d7db9 to 2bb2ec78 is one bundle.
- The last step is +0.40, inside noise. The same idea scored 1298.56 c (115fe2b1), 1302.29 c (53523dd4) and 1300.37 W (ab6529ec) elsewhere.
- His local NVL ablations [claim]: 64-bit reductions +0.052%; removing 5D W1/W2 -0.058%; `RED_EF=0` -0.461%; whole tree vs 36f3bc11 +0.180%, about +2.3 TOPS.
- By elimination, his unpublished-elsewhere parts (H4 seam, 10-band Y1, embed changes) are the likeliest carriers. That is inference, not measurement.

## Recommendation

1. Use c526d140 as the base.
2. On the node, test L7 and L4 separately against it (ABBA), then L5 as a one-line check. Register gate and exactness first: none of the patches has been compiled.
3. Hand-port L3 only if L7 or L4 shows a gain. Try L1 as an alternative to L4.
4. L2 can be judged from the end-of-trial timeline instead of TOPS.

## Method limits

- Most single-change runs use a parent chosen for a high, cool score, so parent-to-child differences lean negative. I used family means where possible.
- Family comparisons are observational, and I chose the seven "neutral" 36f3bc11 children after seeing scores. Read +0.49 as weak support.
- Warm late means by two-hour window show no upward drift before c526d140 ran; ab6529ec, six minutes earlier, read 1300.37.

## Files

All in `<local-scratch>/swarm5/harvest/`.
- `L4_*`, `L5_*`, `L6_*`, `L7_*`: apply to c526d140 with `patch -p1`, alone or together.
- `L1_*`, `L2_*`, `L3_*` (`_SOURCE`): the original authors' diffs. On c526d140, 12 of 19, 7 of 26 and 4 of 16 hunks fail.
- `L8_side2x1_v3_SOURCE.patch`: the rejected side variant, for reference.
- `parents.txt`: every run with its nearest earlier tree, both late means and the diff size. `lev.py`, `fam.py`: the comparisons above.
