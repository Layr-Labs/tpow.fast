# Probe B: interior of a ranked-protocol trial (probe_interior)

Date 2026-12-22 (UTC). Hardware: `h100-nvl-vm-1`, H100 NVL, 400 W enforced, driver 595.91.07. This is the user's node, **not** the ranked host.
All runs use the real solver through its real protocol (no synthetic kernels). In job 12796 the harness audited 18 units per trial with 0 mismatches. Jobs 12797 and 12808 timed `final_pure` without checking its output.
Labels: [measured: job] or [estimate].

## Answer

1. **Interior power is pinned near the cap.** Steady state is 394.7-395.4 W by three independent readings (`power.draw`, `power.draw.instant`, energy counter), with SW power cap (0x4) active from the first sample after RUN. The governor settles about 5 W under 400 W. [measured: 12796]
2. **The harness mean is an averaging artefact.** It read 366.4 / 368.5 / 370.8 W for trials whose interior was 394.8 / 394.7 / 395.1 W. Head and tail averaging explains 28.3 / 26.2 / 24.3 W, that is 83-84% of the distance to 400 W. The remaining ~5 W is the governor's own margin. [measured: 12796]
3. **The clock is biased the other way.** The harness said 1,388 / 1,385 / 1,377 MHz; the interior ran at 1,350 / 1,347 / 1,346 MHz. "14% idle" used the inflated clock and the wrong scale. Interior TOPS/(1.081344 x MHz) is 0.895-0.897, against the 0.906 earlier notes measured for a bare wgmma loop. [measured: 12796; 0.906 from synthesis.md, not re-measured]
4. **There is no start-up cost to recover.** The fitted intercept is -7.2 +- 1.1 ms (n=21, start temperature as covariate). It is negative: the first ~0.85 s runs above the steady clock and more than pays for set-up. [measured: 12797, 12808]
5. **Nothing here supports 1500.** The unused power is 5 W out of 400.

## How the harness averages (from the source, then reproduced)

- `Sampler::start_monitored` spawns `nvidia-smi --loop-ms=100` just before `run()` writes RUN. It is killed after the last digest byte, a CPU/PID/foreign-context check and `EXIT_GRACE` = 500 ms. The mean is the plain average of all rows (`tpow-bench.rs`, `worker.rs`, `gpu.rs`).
- Measured window: sampler process appears 6-9 ms before RUN, first row 36-99 ms after RUN, sampler gone 620-627 ms after the last byte. 75 rows, 6 of them after the last byte. [measured: 12796]
- Reading my own log at those row times (row period 100.2 ms, chosen as the value that matches all three trials) gives 366.42 / 368.51 / 370.78 W and 1,387.8 / 1,385.0 / 1,377.6 MHz. The harness reported 366.42 / 368.51 / 370.77 W and 1,387.8 / 1,385.0 / 1,377.2 MHz.

**`power.draw` is a trailing average of about 1 s.** Against a trailing boxcar of `power.draw.instant` the RMS error is lowest at a 0.9-1.0 s window (7-11 W) and roughly 4-7x higher at 0.5 or 1.5 s. [measured: 12796, 12797, 12808]. So the head deficit is sensor lag, not low power: the GPU is above 400 W instantaneous at the first refresh after RUN.

## Per-trial results, official `tpow-bench`, `final_bwrap`, 2^22 units (job 12796)

| | trial 0 (warm-up) | trial 1 | trial 2 |
|---|---:|---:|---:|
| Harness seconds / TOPS | 6.9225 / 1,308.77 | 6.9426 / 1,304.98 | 6.9542 / 1,302.81 |
| Harness power mean / max W | 366.42 / 406.15 | 368.51 / 408.68 | 370.77 / 403.89 |
| Harness clock mean / min MHz | 1,387.8 / 1,275 | 1,385.0 / 1,275 | 1,377.2 / 1,275 |
| Harness CPU cores | 1.749 | 1.750 | 1.749 |
| RUN to first sample > 380 W, `power.draw` | 0.957 s | 0.925 s | 0.948 s |
| same, `power.draw.instant` (100 ms refresh) | 0.045 s | 0.110 s | 0.121 s |
| Interior `power.draw`, 1.5 s to end-0.1 s | 394.74 | 394.75 | 395.07 |
| Interior `power.draw.instant` | 394.78 | 395.07 | 395.37 |
| Interior energy counter | 394.67 | 394.76 | 395.06 |
| Interior SM clock MHz | 1,350.0 | 1,347.3 | 1,345.6 |
| Harness deficit from head (first 1.5 s) | 22.8 W | 19.6 W | 19.1 W |
| Harness deficit from tail | 5.6 W | 6.7 W | 5.2 W |
| Clock inflation, head + tail MHz | 10.9 + 26.6 | 6.5 + 31.0 | 9.6 + 22.0 |
| Tail rows: mean `power.draw` / instant W | 325 / 147 | 311 / 111 | 330 / 148 |
| Die at RUN / end (C) | 42 / 54 | 45 / 56 | 47 / 58 |

- Idle head: effectively none (at most ~0.1 s, the sensor refresh). Idle tail: ~0.62 s; true power there falls to ~105 W and the clock returns to 1,785 MHz, while `power.draw` is still decaying.
- Averaged over RUN to last byte only, `power.draw.instant` is 392.4-393.0 W.
- The 55 C gate was already met at every trial (42, 45, 47 C), so it never waited. A ranked host starting hotter would differ.

**Start-up shape, same in all three trials.** A first refresh of 438-495 W, then 401-422 W instantaneous at 1,365-1,380 MHz until ~0.85 s; then, as the 1 s average nears the cap, one over-correction to 1,275 MHz and ~350 W for ~0.1-0.2 s; settled by ~1.2 s. [measured: 12796]

### 0.5 s slices
`-0.5` is the half second before RUN. W and MHz are slice means. The energy counter ticks every ~100 ms, so its slice values jitter by several W; prefer `pinst` per slice.

```
=== trial 0 warmup s=6.9225 TOPS=1308.77
  slice  pdraw  pinst  energyW  sm  T
   -0.5    82.2    96.3   126.9  1785.0  42.0
    0.0   160.3   400.2   392.1  1467.0  47.5
    0.5   313.7   407.3   394.4  1367.4  50.9
    1.0   398.0   386.1   388.9  1335.3  50.7
    1.5   394.8   400.8   395.0  1363.7  52.0
    2.0   395.7   387.2   390.8  1335.7  51.7
    2.5   394.2   403.0   397.3  1358.2  52.4
    3.0   395.0   384.5   390.5  1331.7  52.2
    3.5   394.1   403.9   397.8  1359.5  53.0
    4.0   394.9   384.4   386.5  1339.9  53.0
    4.5   393.6   404.5   403.4  1361.3  53.6
    5.0   395.7   388.7   389.5  1335.3  54.0
    5.5   394.5   397.5   398.1  1359.5  54.0
    6.0   394.5   392.7   390.6  1353.0  54.0
    6.5   395.0   394.8   330.7  1352.7  54.0
    7.0   316.1   103.7    97.4  1746.5  47.2
    7.5   166.2   107.2   103.1  1785.0  46.0
=== trial 1 measured s=6.9426 TOPS=1304.98
  slice  pdraw  pinst  energyW  sm  T
   -0.5   100.3    98.7   115.8  1785.0  45.0
    0.0   165.3   357.6   421.5  1455.7  50.7
    0.5   321.0   404.7   397.9  1360.8  53.6
    1.0   398.4   382.4   391.0  1329.8  53.6
    1.5   393.3   404.4   399.6  1355.9  54.2
    2.0   395.2   384.2   387.1  1332.0  54.0
    2.5   394.5   403.3   401.1  1362.1  54.7
    3.0   395.3   387.6   388.8  1335.0  55.0
    3.5   394.6   399.9   401.5  1358.9  55.0
    4.0   395.4   391.9   391.4  1337.6  55.0
    4.5   394.6   396.8   397.0  1354.9  55.1
    5.0   394.5   394.0   392.9  1351.3  56.0
    5.5   394.7   393.0   393.6  1350.0  56.0
    6.0   395.0   398.3   398.0  1345.8  56.0
    6.5   395.0   376.2   339.1  1347.3  55.9
    7.0   319.6   109.7    99.9  1743.3  49.7
    7.5   178.0   108.8   105.8  1785.0  48.0
=== trial 2 measured s=6.9542 TOPS=1302.81
  slice  pdraw  pinst  energyW  sm  T
   -0.5   101.9    99.5   130.3  1785.0  47.0
    0.0   170.2   357.9   391.3  1479.6  52.9
    0.5   317.3   399.5   392.5  1368.6  55.1
    1.0   396.5   390.2   393.5  1333.0  55.4
    1.5   394.9   398.7   393.1  1351.0  56.0
    2.0   394.8   391.0   395.5  1346.3  55.6
    2.5   394.9   396.8   392.7  1347.7  56.2
    3.0   395.5   394.2   396.7  1345.8  56.2
    3.5   394.9   396.8   394.5  1349.0  57.0
    4.0   395.3   393.9   394.9  1341.5  56.8
    4.5   394.8   395.5   393.9  1344.5  57.0
    5.0   395.3   394.2   398.4  1343.0  57.0
    5.5   394.9   394.8   394.5  1341.8  57.2
    6.0   395.6   396.3   399.2  1343.0  57.6
    6.5   395.1   395.0   392.1  1342.3  58.0
    7.0   323.2   119.6   102.7  1660.2  51.5
    7.5   185.2   106.7   106.3  1785.0  49.4
```

## Trial-length scaling (`final_pure`, fresh process per run, jobs 12797 and 12808)

Interleaved. A separate heater process ran before each trial, so starts were 48-52 C except one at 46 C. The first run of job 12808 (44 C) is excluded.

| Units | n | mean TOPS | sd |
|---|---:|---:|---:|
| 2^20 | 7 | 1,298.23 | 3.03 |
| 2^21 | 7 | 1,295.34 | 2.73 |
| 2^22 | 7 | 1,295.52 | 4.55 |

| Fit of wall = a + b x units | a (ms) | asymptotic TOPS |
|---|---:|---:|
| relative-error weights, start temperature as covariate, n=21 (preferred) | **-7.2 +- 1.1** | 1,293.5 at a 50 C start |
| relative-error weights, no temperature term, n=20 | -6.3 +- 3.3 | 1,293.4 |
| ordinary least squares, n=20 | -5.1 +- 6.6 | 1,293.9 |
| relative-error weights, starts >= 50 C only, n=14 | -8.0 +- 2.4 | 1,291.1 |

- n=20 drops the first run of each job. The errors are statistical only.
- The intercept is a net figure: real fixed costs (model generation is 2.6 ms in the notes) minus the fast first 0.85 s. My rough split is +17 ms gained at ~+2% clock, -8 ms in the dip, leaving a few ms of real fixed cost [estimate]. Removing 5 ms would be worth ~0.9 TOPS [estimate].
- Caveat: 2^20 and 2^21 are not whole numbers of 418,176-unit bundles. Single whole-bundle runs gave 1,288.1 (3 bundles), 1,289.6 (5) and 1,289.3 (10), all at a 51 C start; one run each, not in the fit.

## Temperature

- **Within a trial:** the die sensor jumps 6-8 C within ~0.15 s of RUN, then climbs ~4-5 C over the rest of the trial, and drops ~6 C within ~0.5 s of the end. [measured: 12796]
- **Between trials, 46-52 C start:** -2.09 +- 0.09 TOPS per C of start temperature (n=7 runs of 2^22, two jobs), at constant 395.3-395.9 W; clock -2.1 +- 0.4 MHz per C. The covariate fit over all lengths gives -1.85 +- 0.15. [measured: 12797, 12808]
- **It does not extrapolate.** Ten back-to-back runs (starts 52-58 C, end 62-66 C) stayed within 1,289.3-1,295.1. Over all 17 runs the slope is only -0.68 +- 0.20 per C. [measured: 12808]
- **Unexplained step:** between soak runs 3 and 4, TOPS rose 1,289.3 to 1,295.1 and clock 1,323 to 1,336 MHz at the same power and nearly the same temperature. I did not find the cause. It is as large as most candidate gains, so A/B tests need interleaving.
- **Instantaneous throughput:** visible only per bundle (~0.70 s). The bundle-to-bundle pattern (about 1,285 to 1,301 TOPS) is larger than the thermal trend, so a within-trial slope is not resolved. First four against last four steady intervals differ by about -3 TOPS.

## What this implies for the ranked host [estimate]

The notes list ranked runs at ~369 W, ~1,402 MHz and 1,297-1,299 TOPS. The node's harness numbers are close (368.5-370.8 W, 1,377-1,385 MHz, 1,303-1,305 TOPS). Applying the node's corrections gives a ranked interior near 393-395 W and ~1,365-1,370 MHz. No time-resolved ranked data exists, so this is inference.

## Not done

- No time-resolved data from the ranked host.
- No start at the 55 C gate through the harness; the node cools too fast.
- Sub-100 ms power: the instantaneous sensor and energy counter refresh every ~100 ms and the clock every ~100-200 ms, so L12/L34 phase power is not resolved.
- `final_bwrap` was not used for the length scaling; that used `final_pure`.

## Jobs and files

| Job | Node | Elapsed | Content |
|---|---|---:|---|
| 12794 | h100-sxm-1 | 22 s | smoke test |
| 12796 | h100-nvl-vm-1 | 34 s | harness, 1 warm-up + 2 trials |
| 12797 | h100-nvl-vm-1 | 73 s | length scaling, 9 runs |
| 12808 | h100-nvl-vm-1 | 208 s | length scaling, 16 runs, then 10-run soak |

NVL total 5.25 GPU-minutes of the 12 allowed.
Remote: `<cluster>/tpow-swarm/probe_interior/` (`logs/jobA_12796.log`, `logs/jobC_12797.log`, `logs/jobD_12808.log`, `logs/smoke.log`; raw data in `out/{nvlA,nvlC,nvlD,nvlSoak}`).
Local copy with the analysis scripts: `<local-scratch>/swarm2/probe_interior/` (`ana.py`, `anaC.py`, `final.py`; logger `glog.c`).
The harness binary was the unmodified prebuilt `tpow-bench`. RUN and sampler times came from polling its `/proc` entries every ~2 ms, and NVML was read every ~10 ms, both from a separate process.
