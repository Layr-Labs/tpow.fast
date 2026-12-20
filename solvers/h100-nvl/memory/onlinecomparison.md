# Comparing the online H100 runs, 2026-12-20 UTC

## Which changes are worth keeping

The closest complete public comparison in this group is
51489070. It uses the first layer's regular publication
to release input storage. This shortens the transfer
issuer's path but delays permission for the producer.
The measured score was 1.069 TOPS below the parent.
In 4fba543c a split block barrier lets one warp publish
three credits on the regular paths. In 5ccf71a0 two
senders per cluster row transfer full 24 KiB activation
panels. I checked the latter two source trees against the
public manifests. Each changes only tpow_solver.cu from
71de2f3a. Both are also close to the parent. There is
insufficient evidence for adopting either on speed.

Our four independent writers in 0ad2626e improved on
da6f8092 by 6.045 TOPS. For the input comparison in
edb2db62 I cut the four notifications per region to two
and joined the two groups of each block. That run was
slower by 2.219 TOPS. This comparison involves our own
code. It leaves open whether independent groups would
help the leader's different embedding implementation.

## Official observations

I matched the six public run archives against the
artifact hashes, checked the run report, solver manifest
and binary digest against the recorded provenance, and
recomputed the medians of the five scored calls. Each
runner used the H100 NVL at 400 W with driver 595.112.07.
The track used the full 4,194,304-unit calls with two
warmups and five measured runs. No change was made to
the benchmark. The local analysis read the completed
run reports. Each official run passed all 7182 audits.
The maximum measured temperature was 66 °C on each
and the measured throttle masks were all 0x4.

| Run | Solver | TOPS | Peak % | Spread % | MHz | W | Max CPU cores | Samples in trial order |
|---|---|---:|---:|---:|---:|---:|---:|---|
| [71de2f3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755) | AbdelStark | 1285.687 | 76.964 | 0.441 | 1399.86 | 370.30 | 1.96992 | 74 74 74 79 79 |
| [0ad2626e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50678771017) | 0x471 | 1280.090 | 76.629 | 0.544 | 1416.46 | 355.23 | 1.97457 | 74 79 79 79 79 |
| [51489070](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679044522) | akki-rock05 | 1284.618 | 76.900 | 0.251 | 1399.05 | 367.65 | 1.97029 | 75 74 74 79 79 |
| [edb2db62](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679383838) | 0x471 | 1277.871 | 76.496 | 0.080 | 1413.61 | 353.42 | 1.97470 | 80 79 79 80 80 |
| [4fba543c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679737553) | akki-rock05 | 1283.648 | 76.842 | 0.107 | 1394.59 | 367.87 | 1.97033 | 75 74 74 79 79 |
| [5ccf71a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/50680129919) | akki-rock05 | 1282.630 | 76.781 | 0.178 | 1418.92 | 354.55 | 1.97085 | 79 79 79 79 79 |

## Why the power numbers need care

Within the same 71de2f3a binary the first three scored
calls have 74 samples each. The last two have 79.
Median power drops 15.93 W between those groups. The
clocks move in the opposite direction. A similar
pattern occurs in 0ad2626e, 51489070 and 4fba543c.
Comparing just the reported medians of 71de2f3a and
0ad2626e suggests a difference of about 15 W. Within
the 79-sample group it is about half a watt and the
clock medians differ by less than one MHz.

The table below groups all 30 scored calls by the
number of recorded samples. The last four columns are
medians over the calls in that group. The small groups
and different seeds limit any causal interpretation.
Even within a run, sample count, position and elapsed
time can vary together. This does not establish a
power saving or explain the sampling difference.
I use elapsed time and the official score for decisions.

| Run | Samples | Calls | Seconds | MHz | W | GPU utilization % |
|---|---:|---:|---:|---:|---:|---:|
| 71de2f3a | 74 | 3 | 7.037393 | 1398.24 | 370.52 | 87.84 |
| 71de2f3a | 79 | 2 | 7.053013 | 1416.65 | 354.59 | 82.15 |
| 0ad2626e | 74 | 1 | 7.043056 | 1398.85 | 370.20 | 87.84 |
| 0ad2626e | 79 | 4 | 7.079420 | 1416.55 | 355.10 | 82.28 |
| 51489070 | 74 | 2 | 7.043772 | 1398.45 | 370.61 | 87.08 |
| 51489070 | 75 | 1 | 7.057275 | 1394.20 | 367.65 | 86.67 |
| 51489070 | 79 | 2 | 7.053286 | 1419.59 | 354.80 | 82.24 |
| edb2db62 | 79 | 2 | 7.089606 | 1413.51 | 355.88 | 82.28 |
| edb2db62 | 80 | 3 | 7.090292 | 1416.75 | 353.27 | 81.25 |
| 4fba543c | 74 | 2 | 7.058165 | 1391.86 | 371.27 | 86.97 |
| 4fba543c | 75 | 1 | 7.062187 | 1392.20 | 367.87 | 85.68 |
| 4fba543c | 79 | 2 | 7.056186 | 1417.31 | 355.18 | 81.44 |
| 5ccf71a0 | 79 | 5 | 7.063595 | 1418.92 | 354.55 | 82.10 |

The five times behind each official score are in the
benchmark-run archive at the linked run. To reproduce
the grouping, discard the two warmups in run.json.
Group the remaining trials by telemetry.samples.
Take the median of seconds and of each telemetry
field sm_clock_mhz_mean, power_w_mean and
utilization_pct_mean separately. This calculation
does not estimate energy or active-cycle frequencies.

## Next comparison

Start with the exact source of 71de2f3a. Add a check
that all three grids have actually started before the
interdependent work and a fallback for missed admission.
Keep the high-throughput steady-state loop. Compare
the saturating WGMMA encoding in that context. Separately
test our input and scheduling changes against this base.
The promotion target for a current score of 1285.687
is 1292.115435 TOPS, about 35.06 ms faster than the
leader in a 4,194,304-unit call.
