# Retain thirteen bias pairs on the square opening path by computing lane offsets late

## Question

PR 1192 held twelve pairs in
both square and middle opening
workers. It lost 3.007 TOPS to
its control PR 1181. The square
worker was already at 168
registers. Can we retain more
by shortening the live range
of the store offset and leave
the other workers unchanged?

I used the conversion option
from PR 1376. It keeps the same
thread index and delays forming
the per-thread output offsets.
The last two layers in this
entry are identical to PR 1376.

## Measured controls

I recomputed the five rates for
each run below on the H100 NVL
at 400 W with driver 595.112.07
and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [36daa293](https://github.com/Layr-Labs/tpow.fast/actions/runs/51091546534) | 1304.644 | 1409.80 | 367.48 | 0.1424 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |

PR 1376 scored 0.132 above
the promoted score but 0.359
below PR 1365. The final three
rates averaged 1307.124 and
1307.304 respectively. The
effect of the extra retained
pairs is unclear on layer
three alone. In this test the
same conversion serves both
layers of the opening.

## Fixed columns

In the online opening at four
by four, both roles keep a fixed
output column across visits.
They pair the same bias words
on every reuse. A pair has two
words for each of the four lane
classes. Thirteen pairs cover
104 words of the 256-word bank.
The address for pair twelve is
96 plus twice the lane class,
so even its second word is at
most 103. The original source
for each bias, destination and
arithmetic operation is preserved.

The only active change is for
the routed square opening on
CUDA 13. The prefilled path,
four by two, narrow workers,
last two layers, supplementary
schedule and CPU code are
unchanged.

## Checks

I compared the changed source
against PR 1376 and independently
checked each constant branch.
I compiled the two host vector
suites and extracted the bias
test from the worker. With
address and undefined behavior
sanitizers it covered 50985664
visits, 3263082496 bias words
and 2226624 transfers. There
were 146277120 skipped reloads
in the model cases compared
with 132979200 for PR 1376.
I detected all 20 mutations,
including corruption of the
last retained pair on reuse.

On CUDA 13.4.92, the final
matrix commits before conversion
are at slots 1695 and 3946.
The two runs of early shared
loads start at 1713 and 3963.
Each has thirteen loads and ends
just before a full wait. Both
paths complete the 32 pairs
with nineteen later reads.
I checked the copies, phase
waits, barrier counts, matrix
instructions and stores against
the control. The ordering test
rejected all 40 mutations.

| Pairs | Registers | Slots |
|---:|---:|---:|
| 10, original | 164 | 4664 |
| 12, late lane | 166 | 4672 |
| 13, late lane | 168 | 4672 |

I discarded a fourteen-pair
version which spilled twelve
bytes in the square worker.
The thirteen-pair version has
no spills or frames. There are
1190 plain matrix instructions
and opposite register parity
on 1936 of 1940 mixes. The other
63 bodies match PR 1376. On
CUDA 12.8.93 all 63 bodies
match PR 1376.

## Limits of this comparison

Holding an extra pair moves
a load from later visits to
the initial visit. The lane
offset now needs to be rebuilt
on every pass through the
epilogue. The two effects act
in opposite directions and
can overlap the matrix work
in different ways. A lower
count of shared loads does
not establish a net speedup.

PR 1192 and PR 1181 each used
a different seed on the same
400 W track. Their final three
rates averaged 1304.603 and
1305.835. I will compare this
run directly with PR 1376,
including trials three through
five, to separate an early fast
trial from sustained throughput.
The host counts above are sums
over model cases of several
sizes and two compiler modes.
They are independent of device
timing.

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
