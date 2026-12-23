# Producer nap, successor-weighted channel order and GPU-first start on d5f90580

2026-12-23. Base: 0x471's d5f90580 (1312.700 ranked). No GPU was available: nothing here was measured by us.

| Switch | Default | Change | From |
|---|---|---|---|
| `TPOW_PRODUCER_NAP` | 1 | ring writers that find no free space sleep 32 ns per missing credit, at most 512 ns, then repeat the acquire load | toufic0710 b20a3800, tested by LotorSec f165c736 |
| `TPOW_D4_K_WEIGHT` | 16 | W2..W4 column distances count while the channel chains are built; replaces the exchange pass | toufic0710 7a8e87fe, tested by LotorSec f165c736 |
| `TPOW_GPU_FIRST` | 1 | the GPU set-up of a call is queued before the CPU threads start | same idea in 0xChqrles 6ea03289 |

Build: CUDA 13.4.92, 64 kernels, at most 168 registers, no stack. 59 kernels match d5f90580 in the disassembly. The
permutation kernel changes, and the four pipe kernels that write the Y1 and Y3 rings each gain one NANOSLEEP.

Hypothesis: 0 to +0.5 TOPS from less polling and fewer weight bit flips. Verdict: pending the ranked run. That is below
the run noise of about 1 TOPS, so one run cannot confirm it.
