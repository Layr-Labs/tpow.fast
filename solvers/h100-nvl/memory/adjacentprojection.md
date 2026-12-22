# Place both projection pages together for one local eight KiB transfer

## Hypothesis

There are sixteen projection tiles.
Each is read many times in L4.
A tile is 8192 bytes and the low
address bit in the L2 placement
model changes at 4096. Keeping both
pages on the side where the head
runs could save traffic between
the two halves of the device.

I adapted the placement from
AbdelStark in PR 1232. That version
separated the pages by 16384
bytes and issued two 4096 byte
copies. I want to test placement
while keeping the single 8192
byte copy. PR 1209 is my parent.
I retained the early release from
PR 1198 and the three senders of
the upper weight panel.

## Measured comparisons

I checked sources and recomputed
all five rates from official runs
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |

PR 1232 also changed channel
assignment, the number of strips
and host scheduling. It averaged
1305.888 over the last three trials.
PR 1198 averaged 1307.442 and PR
1209 averaged 1307.292. I kept
the original assignments, five
strips, host code and ring layouts
of the latter.

## Two pages with matching parity

The placement model already used
by the opening pipeline takes
the parity of address bits 12,
13, 15, 17 and 19 with a phase
per 2 MiB page. I use the same
measurement for the upper half
of the existing 64 MiB weight
scratch allocation during init.

Each tile has its own 32 KiB
interval. The first 16 intervals
fit in the first 512 KiB, so they
share a phase and bit 19 is zero.
The column contributes bits zero
and two of the column number.
Within each interval pages one
and two both have low parity one.
Pages three and four both have
low parity zero. I select the
appropriate pair using a start of
4096 or 12288 within that interval.
Both starts are aligned for the
original bulk copy. A placement
prediction error can only affect
locality. The producer and consumer
use the same pointer table.

## Storage lifetime

Only tpow_solver.cu differs.
The 128 byte constant table is
cleared at allocation and set
before enabling the pipeline.
The alternate layout applies with
CUDA 13, linear closing weights
and the existing L4 placement.

Both model preparation paths
finish the repack of W4 through
W2 before packing W5 on the same
stream. The later W1 repack only
reads the first matrix. The opening
pair writes the lower 32 MiB.
Neither operation can touch the
selected pages in the upper half.
The original W5 destination is
still written for the fallback.
The extra 128 KiB of writes take
place once per model. The same
permutation and swizzle are used
for both copies.

## Checks

I replayed the actual pointer
builder on all 65536 possible
placement words. All 2097152
pages matched an independent
search for the first adjacent
pair with the desired parity.
I extracted the packing code
from the control and candidate
and checked it against a separate
index calculation. For each of
five modes including the null
table I used sixteen different
models, with identity, reversed
and shuffled permutations. I
checked 10485760 packed bytes,
5120 complete tile reads, the
two supplemental lanes, untouched
gaps and guards on both sides.
Twelve injected faults were caught.

The early upper panel replay
matched the parent for both CUDA
paths. Its dependency graph
ordered 45056 events and caught
five injected errors. The host,
bias, credit, progress, D4 and
dirty-buffer checks match PR 1209.

## Native alternatives

The same change on PR 1198 used
an eight byte frame with four
bytes of spills in the square
closing body. I held that version
back. On PR 1209 with CUDA 13.4.92
all 63 bodies are free of frames
and spills. Three bodies change.
The square closing body grows
from 3776 to 3784 instructions
at 168 registers. The paired body
goes from 4896 to 4888 at 160.
Packing grows from 48 to 64 and
uses one extra register. All 1936
mixes preserve opposite parity
and there are 1190 plain matrix
instructions.

On CUDA 12.8.93 the projection
uses the original linear source.
The compiler dropped the 56 byte
closing frame. The other 62
bodies match PR 1209, including
the original 24 byte frame.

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
