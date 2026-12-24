# Ranked-host noise, h100-nvl, 2026-12-17 to 2026-12-22 00:36 UTC

Labels: [official] = from all_submissions; [estimate] = computed here. No note-claims are used as evidence.
Scripts and data: group.py, pairs.py, oldpairs.py, hosts.py, s2.py to s6.py, keys.json, dist.pkl in this directory.
"Identical" = same solver files outside memory/ and *.md after stripping comments and whitespace.

## Answer

| quantity | value |
|---|---|
| Run-to-run SD of one official score | about 1.7 TOPS (0.13%); plausible range 0.8 to 2.5 [estimate] |
| Frontier code true mean, queue busy (warm GPU) | 1297.7 +/- 0.6 [estimate]; promoted draw 1299.391 [official] was about 1.7 lucky |
| True gain for 50% chance of > 1305.888 | +8.2 TOPS (+0.63%), i.e. true mean 1305.9 |
| True gain for 90% chance | +10.4 TOPS (+0.80%), i.e. true mean 1308.1 (range +9.2 to +11.4 for SD 0.8 to 2.5) |
| If the run starts after an idle gap | scores read about 1 to 2 TOPS higher, so the requirement drops by that much |

## 1. Identical-code groups

The exact frontier tree was never resubmitted. Since the frontier there is only ONE identical-code pair.
All history gives 6 groups, 13 runs, 7 degrees of freedom [official scores]:

| group | scores | notes |
|---|---|---|
| 40fa79fd, bb7f53dc, e9af9471 | 1245.619, 1241.964, 1246.972 | 51 min span |
| 32da4f77, 0974d2bb | 1235.570, 1235.130 | 20 min |
| d77608a7, 1443c1f2 | 1237.436, 1241.500 | 8 h apart, second probably after an idle gap |
| d1b559a6, 588790d8 | 1245.678, 1249.828 | 28 h apart |
| 11ae5021, c8d1cc18 | 1276.698, 1273.383 | 55 min |
| 327415e6, 79313c3c | 1300.247, 1297.073 | 7 min; first one started after an idle gap |

(e6cfeca1 has the same code as our HEAD cc73dfe: 1297.471, a single run. 7d18ca44 is origin/main itself.)

SD estimates, scaled to about 1297 TOPS:

| method | SD | caveat |
|---|---|---|
| identical code, pooled | 2.50, 95% CI 1.65 to 5.1 (df 7) | mostly pre-frontier kernels |
| 10 near-copies of the frontier (one constant, or 4 to 40 changed lines) | 0.72, CI 0.50 to 1.32 (df 9) | all warm starts, one day; edits can only add variance on average |
| post-frontier families, code distance <= 2 lines | 1.65 (df 15) | includes real edit effects |
| same, distance <= 4 / <= 6 | 1.80 (df 32) / 1.67 (df 42) | same |
| pre-frontier pairs, distance <= 2, median-based | 2.46 (102 pairs) | same, pairs overlap |

The two cleanest estimates (2.50 and 0.72) disagree by more than chance (variance ratio about 12), so noise is not
one constant. Pooled they give 1.74. I use 1.7. Treat it as uncertain by a factor of about 1.5 either way.

Dependence on conditions: the only clear one is the idle gap (section 3). Time of day and temp_c_max cannot be tested
from identical groups (too few; temp is 66 in nearly all of them).

## 2. Frontier true mean

Near-copies of 7d18ca44 [official]: 6c30afc0 1297.765, 7d9077de 1297.764, 900adeb8 1298.274, bba231fb 1297.311,
d66821f8 1296.075, 2127bc18 1296.574, d76649f1 1296.787, c7e3cffe 1297.848, 53bc5f86 1297.672, 13801cd6 1298.163.
Mean 1297.42, SEM 0.23. None beat 1299.391.
Combining with the frontier's own draw (weight about 1/4) gives 1297.7 +/- 0.6 [estimate].
Weak point: this assumes ten small edits are neutral on average; if they were slightly harmful the truth is nearer 1298.
Part of the lucky draw is visible: 7d18ca44 had 11 min since the previous submission and its first two trials were high
(1300.2, 1301.8, then 1299.4, 1297.7, 1298.8).

## 3. Trials within a run

Score = median of the 5 measured trials (score x median seconds is constant at 9059.976).

| | trial 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|
| warm start, n=168, TOPS vs mean of trials 3-5 | -0.1 | -1.1 | +0.5 | -0.1 | -0.3 |
| cold start, n=50 | +5.7 | +1.4 | -0.8 | +0.5 | +0.3 |

Within-run trial SD: 0.13% rms, 0.11% typical (1.4 to 1.7 TOPS). A median of 5 such trials alone has SE about 0.8 TOPS.
"Cold" is defined here as trial 1 more than 3.5 TOPS above the mean of trials 3-5.

There is no slow warm-up. The opposite happens: after the queue has been idle the first trial is FASTER.
Idle time was reconstructed from creation times assuming 3.25 min per run (best fit, approximate):

| estimated idle before run | n | share cold | median trial-1 excess | median score |
|---|---|---|---|---|
| 0 | 158 | 11% | 0.1 | 1297.36 |
| 0-1 min | 13 | 38% | -0.1 | 1298.54 |
| 1-2 | 17 | 47% | 3.0 | 1298.80 |
| 2-3 | 8 | 75% | 4.0 | 1300.32 |
| 3-5 | 8 | 62% | 5.3 | 1299.51 |
| 5-8 | 9 | 67% | 5.4 | 1301.71 |
| 8-30 | 5 | 60% | 5.1 | 1299.75 |

Those score medians mix in code quality. Holding code family fixed, the cold bonus on the official score is
+1.9 +/- 0.7 (distance <= 4), +1.8 +/- 0.55 (<= 8), +1.2 +/- 0.36 (<= 20). Using estimated idle > 1 min instead of the
trial pattern: +1.05 to +1.5. On the mean of trials 3-5 the bonus is small and not significant at the tighter distances.
Consequence: 72% of the 25 best post-frontier scores are cold starts, against 23% of all runs. Compare solvers on the
mean of trials 3-5, not on the headline score. On that measure the best are 46d2683e 1302.62, 36f3bc11 1302.59,
693ba1e5 1302.08, 30455fe6 1301.99, 262ec355 1301.94, cba6058c 1301.93 (themselves selected maxima, so optimistic).

## 4. Covariates (218 post-frontier runs scoring > 1290, Huber regression)

| relation | slope | comment |
|---|---|---|
| power_w | -3.04 +/- 0.09 TOPS/W, Spearman -0.90 | same within code families (-2.6, -0.90) |
| clock_mhz | +0.37 +/- 0.02 TOPS/MHz, 0.67 | same within families (+0.35); vanishes once power is included |
| temp_c max | -2.9 +/- 0.35 TOPS/C, -0.41 | 64-65 C marks cold starts; vanishes once power is included |
| spread | +0.25 rank correlation | also a marker of cold starts |
| cpu | none (7 +/- 11) | nearly constant at 1.95, close to the 2.0 limit |
| hours since frontier | +0.25 +/- 0.02 TOPS/h | mostly better code, see below |

Power also moves with pure noise: the identical pair 327415e6/79313c3c differs by -0.93 W and +3.17 TOPS. So a lower
power_w in one run is not independent evidence that the code is better. The relation holds only among power-limited runs:
runs near 354 W with clocks of 1425 to 1485 MHz score 1228 to 1286 (consistent with stalls rather than the power limit).

## 5. Required gain

Threshold 1305.888, frontier mean 1297.7. Required true mean = 1305.888 + z x SD.

| SD | 50% | 90% |
|---|---|---|
| 0.8 | +8.2 (+0.63%) | +9.2 (+0.71%) |
| 1.7 | +8.2 (+0.63%) | +10.4 (+0.80%) |
| 2.5 | +8.2 (+0.63%) | +11.4 (+0.88%) |

Relative to the promoted 1299.391 these are 1.7 smaller. The +/- 0.6 uncertainty on the frontier mean shifts every cell.
The unmodified frontier has essentially no chance of crossing by luck (4.8 SD). A real +4 (about 0.3%) is still 2.5 SD short.

## 6. Drifts and oddities

- Two hosts on 2026-12-18. Between 01:45 and 19:24 UTC, 43 runs report temp_c_max 46-48 C, interleaved with 65-66 C runs.
  Six of the eight cool runs with a near-copy (4 to 12 differing lines) on the hot side score 15.5 to 19.3 TOPS higher
  (about +1.4%); the other two are lower by 8 to 9, presumably because of their edits. The accepted 7bc77a09 (1269.331)
  was one of the cool runs. No cool run has appeared since. That a second machine was involved is an inference from temperature.
- No detectable host drift from 08:00 to 17:00 on 12-21: near-copies of the frontier trend +0.12 +/- 0.27 TOPS/h.
  After 17:00 no near-copy of the frontier was run, so later drift cannot be excluded.
- At fixed power (368.5 W) the fitted score is 1298.27 in the first 8 h and 1298.71 after: no visible step.
- Detrended consecutive scores are uncorrelated (lag-1 0.04).
- Edits of a good parent score lower: median change -1.5 TOPS at distance <= 4. This is what regression to the mean
  predicts when parents are picked for a high score; do not read each one as a harmful edit.
- No bimodality in the post-frontier scores beyond the cold/warm mixture; there is a left tail of genuine regressions.
