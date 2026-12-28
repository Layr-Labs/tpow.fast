# early1: send the next tile's step 1 from inside the L1/L2 conversion (2026-12-28)

This is the d2d86683 tree with one change, `TPOW_EARLY_STEP1 1` (tpow_solver.cu:20-43). In layers 1 and 2 under `TPOW_OWN_END`, the warp-0 issuer sends the TMA loads of the next tile's step 1 from inside the requant/conversion. Before this change it sent them only after the conversion.

- Part `N0` runs at the start of the conversion and again after `S0S1`. It sends only if a non-blocking `mbarrier.test_wait` shows that slot 1 is already free. The barrier and parity it tests are exactly the ones `issue_step(., 1)` waits on (`empty + 8*((t+2)&3)`, parity `((t+14)>>2)&1` with t=1).
- If the slot is not free, the usual place at step 0 sends the loads. An `early1` flag guarantees exactly one send per step.

Hypothesis: warpgroup 0 issues and lags by about 900-1,900 cycles (overlap.md, tck0), so the lead warpgroups wait for step-1 data at every tile turn. Mainloop tiles run 49.75-50.7k cycles against the 49,152-cycle ideal (registertiles.md, frontier.md).

Estimate: +0.2-0.5 %, unmeasured. Build with CUDA 13.4.92 sm_90a: 0 spill/stack and 0 C75. Register counts: front 4x2 160→163, front 4x4 167→168.

Mode 2 (`N1`, which waits for the slot after S0S1) also builds, but is not submitted.
