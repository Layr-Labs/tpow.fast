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

Not known when this file was written. See the public score of the submission that adds this file.
If the total of clock cycles per trial (median seconds x median SM clock) is the same as in `04832898` (9738 million) and the clock is higher, the setting saved power.
