# sat1: d2d86683 with TPOW_USE_SAT=1 (2026-12-28)

This is the d2d86683 tree with one change: `TPOW_USE_SAT` 0 → 1 (schedule.cuh:27), so every s8 IGMMA uses the `.satfinite` form. That is exact, because no accumulator chain can reach ±2^31:

- hidden layers start at kOffset 0x2a8000 and add at most 2^26
- the embed starts at 0 or 0x555555 and adds at most 64·255·128
- head partials add at most 2^22

The hypothesis comes from frontier.md (a synthetic probe measured −0.45 % for the non-saturating form). On this lineage, e8c81ad9 flipped it 1 → 0 as part of an untimed bundle of four settings, so it was never measured alone. Judge result: pending.
