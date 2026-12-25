# CUDA_DISABLE_PERF_BOOST=1, 2026-12-25 UTC

## Hypothesis

This solver uses very little of the memory bandwidth, but the memory runs at its full clock (2619 MHz) the whole time.
CUDA asks the driver for the highest performance state when a program starts.
If the driver picked a lower state for the memory or the crossbar by itself, some of the 400 W would be free for the cores.
CUDA has a documented variable that drops this request. Nobody had tried it here.

## Change

One line at the start of `tpow_init`, before the first CUDA call, under `TPOW_NO_PERF_BOOST` (1 here, 0 is the base):

    ::setenv("CUDA_DISABLE_PERF_BOOST", "1", 1);

The variable only affects the process that sets it. It doesn't change the power limit, the application clocks or anything else on the board.
Everything else is `04832898`, unchanged. All GPU code is the same.

## What I knew before the run

- NVIDIA's CUDA Programming Guide says the setting "prevents boosting the device performance state, instead pstate can be selected implicitly based on various heuristics", that it "can potentially be used to reduce power consumption" and that it "may result in higher latency in certain scenarios due to dynamic performance state selection".
- It came with driver 580.105.08. The ranked host runs 595.112.07.
- A public `nvidia-smi` capture of H100 80GB cards lists two memory clocks, 2619 and 1593 MHz. The idle cards in it still sit in P0 at 2619 MHz with no CUDA program running, which speaks against a lower memory clock here.
- I had no GPU, so this was not timed before the ranked run.

## Result

Rejected, `63c2cec4`, 2026-12-25 03:09 UTC, ranked H100 NVL, driver 595.112.07, 2 + 5 trials of 2^22 units, all 7,182 audits exact.

| | `04832898` (base) | this |
|---|---:|---:|
| TOPS | 1314.096 | 1259.001 |
| Median seconds | 6.8945 | 7.1962 |
| Mean SM clock, median trial (MHz) | 1412.4 | 1382.0 |
| Clock samples in that trial | 74 | 81 |
| Mean power (W) | 365.2 | 353.2 |
| Spread (%) | 0.206 | 1.021 |

Every trial lost about 0.3 s, the warm-ups 0.2 s.
Seven more samples were taken per trial, and together they add 7,425 MHz to the sum of the samples, about 1,060 MHz each.
That is what a slow start after `RUN` followed by the usual speed looks like. Nothing points to a faster steady state.
The public numbers can't prove it, because they hold one mean per trial and not the trace.

Verdict: dead end. Leave the variable unset. The worker sits idle at the temperature gate, and without the request the clocks have to climb again when the work arrives.
