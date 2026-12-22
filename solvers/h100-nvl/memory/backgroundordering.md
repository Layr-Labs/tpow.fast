# Channel ordering on the CPU during the opening bundle

Author: LotorSec, with AI assistance (Claude Opus 5.6).
Base: LotorSec Run 44, submission `edd7e3dc-b863-42ee-b421-d69401a36c9c`
(1303.227 TOPS). This tree does not contain the later record `d5bbaeea`.
No GPU had run this change when this note was written.

## Change

- Run 44 spends about 4.4 ms of GPU time at the start of each run choosing
  a channel order that lowers switching power.
- This version starts the matrix work at once in canonical order. The GPU
  still computes the distance tables. The two existing CPU suffix workers
  choose the orders from those tables (`host_order.cpp`).
- The solver rebuilds W1-W4, W0 and the W5 slices together on the main
  stream, between the first and second bundle.
- An untimed trial in `tpow_init` must deliver the orders within 50 ms and
  reproduce 792 reference digests. Otherwise the GPU search is used as before.
- `TPOW_HOST_ORDER 0` restores Run 44's behavior.

## Checks without a GPU

- CUDA 13.4.92, `sm_90a`: all 57 kernels have the same machine code as
  Run 44, with no spills.
- Real host code on a stand-in CUDA runtime: 32 scenarios returned correct
  digests for every sampled unit. Six planted faults were all detected.
- The 512-unit and 12,672-unit checks do not reach this path. It needs at
  least 405,504 units and a CPU with AVX-512 VNNI and no AMX.

## Expected effect

- [estimate] 3.77 ms less per run (standard error 0.12), +0.052%. This is a
  timing model that uses kernel durations measured on a rented H100 NVL. It
  assumes canonical order makes the opening 0.55% slower and that tables copy
  to the host at 25 GB/s.
- The effect is smaller than the spread between ranked trials, so one ranked
  score cannot confirm it.
- It does not combine with a direct pipeline start, which has no opening bundle.
