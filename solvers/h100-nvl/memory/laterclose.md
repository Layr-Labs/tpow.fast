# Remove first-visit code from the closing ring lookahead

## Question

The square L4 worker reverses
the hidden dimension in pairs of
panels. At the end of a visit it
issues step zero of the next one.
Only the input changes. The weight
sitting in slot zero stays there,
so the code that would issue a
weight transfer cannot run.

The CUDA 13 build nevertheless
contains that instruction at the
turn, plus loop tests and a second
acquire path for the first visit.
I want to save tests on the live
issuer before barrier ten without
changing that barrier. I inspected
the generated code before and
after the change.

## Measured references

I recalculated all five rates for
each H100 NVL run at 400 W with
driver 595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [157fa9db](https://github.com/Layr-Labs/tpow.fast/actions/runs/51176269893) | 1299.590 | 1416.08 | 367.99 | 0.2641 |
| [b8363a7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177111952) | 1300.077 | 1405.74 | 367.74 | 0.6324 |
| [11c8e021](https://github.com/Layr-Labs/tpow.fast/actions/runs/51179243851) | 1305.797 | 1409.19 | 367.11 | 0.2233 |

PR 1283 kept a single lead signal
and measured 1299.590 TOPS.
My PR 1284 moved a request to
a different warp in the opening,
with a median of 1300.077. I kept
the timing of PR 1198 and applied
the change to just the closing
group with four rows and columns.

PR 1287 measured 1305.797 with
this idea on the opening. I
restored the opening from PR 1198.
The L4 issuer takes a different
path through the final barriers.

## Equivalence

Call the current visit i and the
next one j. The existing condition
requires j less than the number of
visits. Since j is i plus one, it
cannot be zero at this site. In
the call to the copy routine only,
pass two plus the parity bit of j.
It remains a nonzero visit with
the same parity. I use the original
full indices on the ring counters
and everywhere else.

The first panel of step zero is
thirty for even j and two for odd
j. Step fourteen of i had the same
two weight panels in the same slot.
The Y3 ring starts at a multiple
of forty planes selected by the
row pair, plus eight planes on
odd j. Each plane is 49152 bytes.

All four columns still request
12 KiB each with an evict-first
hint. The expected count is 48 KiB
on the first ready word. The wait
is at offset sixteen from empty,
with parity one. There is no bias.
The first visit, step one, the
supplemental repair and the two
narrow groups retain full indices.
The ordinary Y3 acquire and proxy
fence still execute at step fourteen.

## Generated instructions

In the CUDA 13.4.92 square closing
kernel I measured 3728 static slots
against 3776 in PR 1198. It still
uses 168 registers. There is one
fewer bulk multicast site, two
fewer strong global load sites
and one fewer global async fence
site. These are counts in the
image. At runtime the requests
and synchronization are the same.

I checked the named barriers, the
matrix sequence, 1190 plain matrix
instructions in the image and
1936 mixes with opposite operand
parity. There are no spills or
C751 warnings. All 62 other
functions on CUDA 13 and all 63
on CUDA 12.8.93 match PR 1198
byte for byte.

## Checks

I verified the stage macro with
the original argument and extracted
the new expression and transfer
address calculation. I compared
the original visit and the reduced
argument with an independent offset
calculation. This covered 1098368
requests over 64 block roles,
17160 successive indices per role
and two additional index boundaries.
All fourteen mutations failed.

The earlier projection handoff
still passed the ordering model on
45 schedules. It caught the same
51 negative tests, including two
on the shared overlap. The original
bias and dependency models have
identical inputs.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
