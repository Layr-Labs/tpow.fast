# Probe A: bare tensor-core roofline on the H100 NVL at 400 W

All numbers are [measured] on `h100-nvl-vm-1` (driver 595.91.07, 400 W limit) unless marked [estimate]. Synthetic probe, not exact, no solver code path. GPU time used: 10.8 of 18 minutes (sacct: 88 s + 191 s + 369 s).

## Answer

| Start condition, 7.000 s window | Random weights (TOPS) | Ordered weights (TOPS) | Die temperature | Job |
|---|---|---|---|---|
| (a1) Gate only: idle about 2 s after load, start at 55 C, heatsink still warm | 1,467.7 / 1,469.3 | 1,470.2 / 1,471.4 | 55 -> 66 C | 12811 |
| (a2) Really idle for 60-150 s, start at 32-33 C | 1,511.5 / 1,509.8 | 1,513.3 / 1,513.0 | 32 -> 49 C | 12853 |
| (a3) Gate only, but after a cold run, start at 38 C | 1,504.2 | - | 38 -> 52 C | 12853 |
| (b) Soaked | 1,454.3 / 1,451.0 | 1,457.0 / 1,456.2 | 68 -> 70 C | 12811 |

1. "At or below 55 C" does not fix the answer. The die falls from 66 C to 55 C about 2 s after the load stops, while the heatsink is still warm. The same gate therefore gives about 1,470 or about 1,512 depending on how long the card really rested.
2. For the current ranked protocol, a1 looks like the relevant row [inference]. The ranked telemetry quoted in the notes shows `temp_c_max = 65 C` without a sleep (README:1076). The 46 C ranked run (README:357) used a 195 s sleep in init, a route the previous synthesis lists as closed by the organisers. I did not measure the ranked host.
3. 1500 is above the bare loop in the a1 and soaked cases, with zero data movement. It is 0.8% below the bare loop when the card starts cold.
4. Instruction form does not raise the ceiling usefully. Register-A gains 0.7% only if A never has to be loaded. With the load included it loses 0.9%.

## Correction to the earlier figure

The section 13.1 values (1,480 random, 1,491 ordered) were not soaked at 69 C. The original log `carbon_30w_forensics/forensics_nvl.log` shows 55-56 C on those two rows. They agree with this probe: my random-weight fit gives about 1,486 at 56 C, and that probe ran at 99.35% tensor utilisation against 99.99% here, so about 1,476 expected against 1,480 measured [estimate from measured values].

The +10.5 TOPS for ordered weights in 13.1 was one pair. Here ordered weights are worth +2.3 (a1), +2.5 (a2) and +4.0 (soaked) TOPS, two windows per side each.

## Time course (1 s slices, TOPS)

| Window | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|
| a1 random, start 55 C (t0=3.16) | 1487.0 | 1468.4 | 1463.9 | 1464.9 | 1464.5 | 1463.8 | 1461.2 |
| a1 ordered, start 55 C (t0=12.38) | 1491.1 | 1469.3 | 1467.5 | 1467.6 | 1466.4 | 1464.4 | 1464.6 |
| a2 random, start 32 C (t0=150.26) | 1531.3 | 1513.4 | 1509.9 | 1507.9 | 1507.2 | 1505.9 | 1505.0 |
| a2 ordered, start 32 C (t0=217.39) | 1532.1 | 1516.1 | 1512.6 | 1510.6 | 1510.0 | 1505.8 | 1506.0 |
| soaked random (t0=59.00) | 1455.5 | 1454.8 | 1453.9 | 1454.5 | 1453.8 | 1453.7 | 1453.8 |

- The first second is about 1.5% above the rest. The first 0.1 s runs at about 1,584-1,681 TOPS (cool starts), before the clock is pulled down.
- The cap acts on a trailing average of about 1 s, as far as the traces show. For the first 0.8 s instantaneous power sits around 394-415 W while `power.draw` is still climbing. When `power.draw` reaches about 400 W, the clock dips at 0.8-1.0 s (about 1,370-1,450 TOPS), then settles.
- In steady state `power.draw`, the instantaneous field and the energy counter all read about 393-395 W. A flat load therefore sits about 5-6 W under the limit. Throttle reason is always 0x4 (software power cap).
- Temperature explains most of the difference between conditions. Fit over slices 3-7: -2.4 TOPS per C for both weight types (45-70 C, residual sd about 2). Fitted random-weight values: 1,512 at 45 C, 1,488 at 55 C, 1,464 at 65 C, 1,454 at 69 C. The fit mixes two jobs and has no points between 52 and 65 C.

## Instruction form (job 12812, 5 s windows, 70-72 C, at the cap)

Two palindromic passes, 36 windows, 12 of them baseline. Each delta is against the interpolated neighbouring baselines, n=4.

| Variant | Delta TOPS (mean, sd) | Percent |
|---|---|---|
| Baseline repeat, leave-one-out (n=10) | -0.1, 0.7 | 0.0 |
| A from registers, preloaded, no load cost (best case) | +10.6, 1.4 | +0.74 |
| Control: A from shared memory, same two slices reused | +1.0, 2.7 | +0.07 |
| A from registers, reloaded from shared memory for every wgmma | -12.3, 1.7 | -0.85 |
| Unsigned x unsigned | -3.8, 2.0 | -0.26 |
| Two n128 instead of one n256 | -14.1, 1.7 | -0.98 |
| Non-saturating, accumulator start 0x002a8000 (extra variant) | +2.6, 0.2 | +0.18 |

- Baseline windows: 1,437-1,451 TOPS, mean 1,442.4, drifting down as the die warmed.
- All variants ran at 99.99% tensor utilisation, so differences are power only.
- The register-A gain is not caused by reusing the same A data: the control does not show it.
- The reload variant uses one `LDS.128` per thread per wgmma. That is my implementation, at 162 registers; another scheme could cost less.
- An earlier build with 16 A registers was serialised by the compiler (C7512, 32 B stack) and was not run. This matches the register-pressure problem in the earlier notes.

## Method

- Source: `roofline.cu`. The loop body is mode `M_A0_SMEM_WGMMA` of `carbon_30w_forensics/forensics_30w_probe.cu`, with the same operand generator, weight ordering and accumulator reset.
- Changes: one plain 132-block grid instead of the 112+8+12 cluster launch, 256 tiles per grid, queue of 4 grids, and per-SM `clock64` and `globaltimer` stamps on every grid.
- TOPS = `132 x tiles x 192 x 256 x 4096 x 2 / time`, over exactly 7.000 s (5.000 s for forms) from the first SM's start stamp.
- NVML side thread at about 25 ms: `power.draw`, instantaneous power, SM clock, temperature, energy counter, throttle reasons.
- All kernels had STACK:0 and LOCAL:0. SASS was checked for instruction form on the baseline, register-A (both), unsigned and n128 kernels.

## Limits

- One node, one card, one day. The ranked host has another driver and unknown cooling; none of this was measured there.
- Q2 was run soaked only, with random weights only.
- In a1 the card had been busy before the job (58 C and 203 W when it started), so heatsink temperature is uncontrolled and not visible to NVML.
- The bare loop has no epilogue and no data movement, so it is an upper bound for this 192x256 dense structure, not a target.

## Files

- Remote: `<cluster>/tpow-swarm/probe_roofline/` (`src/roofline.cu`, `src/build.sh`, `src/job.sh`, `bin/roofline`, `logs/`)
- Logs: `q1_12811.log`, `q2_12812.log`, `q3_12853.log`, with a `.csv` trace each; SXM smoke run `smoke.log`
- Local copies: `<local-scratch>/swarm2/logs/`, analysis scripts `an.py` and `fit.py` one level up
