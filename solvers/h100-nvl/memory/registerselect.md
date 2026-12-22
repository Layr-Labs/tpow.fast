# Choose each packing selector from its register destinations

## Hypothesis

One selector for all pairs can
keep three original bytes when
the destination is the first
input. It keeps none on a write
to the second input. I want to
make the selector depend on which
register the compiler reuses and
on where the final word is stored.

I adapted the byte-retention idea
from toufic0710 in PR 1237. My
control is PR 1239, which used the
common selector on the three-sender
closing path from PR 1209.

## Controls

I checked sources and recomputed
all five rates from official runs
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [48b34c03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51141959029) | 1306.105 | 1411.62 | 365.92 | 0.4958 |
| [d9d18d51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51142671118) | 1305.846 | 1409.59 | 366.79 | 0.3080 |

The comparisons point in different
directions. The common selector
on PR 1229 raised the median by
3.257 TOPS. On PR 1209 it lowered
the median by 1.482. The temperature
at the beginning of trial one
was 43 C in both selector runs
against 49 C and 44 C respectively
in the two controls. The final
three trials averaged 1309.202
in PR 1237 and 1306.238 in PR 1239.
PR 1240 retained the selectors and
reassigned the closing transfers.
It averaged 1305.841 over the
last three trials. I kept the
transfers from PR 1239.

During the experiment I also read
[PR 1242 by toufic0710](https://github.com/Layr-Labs/tpow.fast/pull/1242).
It independently reported the same
static maximum of 461 on PR 1237.
That version uses 0x7653 for the
first pair when reusing the second
input. I use 0x7634 or 0x7673
depending on reuse of the final
word. I also retained the linear
closing loads and three senders of
my PR 1239 for the comparison.

## Obtaining the masks

I built a version that gives each
pack a unique pair of immediates.
The unused byte indices encode
the position within the loop. The
useful indices encode the layer
by their placement. Each of the
128 final words still contains
the high bytes of the four inputs
in order.

I followed the native instructions
for both temporary results into
the final write. Two bits per
temporary describe the choice.
One marks a write to the second
input register. The other marks
a final write to that temporary.
On a write to a different register
I use the default for the first
input. The code stores four masks
of 32 bits for each of the four
layers. All indices resolve when
the compiler unrolls the loops.

## Selecting the bytes

For each temporary I considered
all 590 selectors with four digits
in the range zero through seven
containing both 3 and 7. A byte
counts on the intermediate write
if the old register contains the
identical source byte in that
position. It counts on the final
write if the desired byte already
occupies that position in the
destination. This ignores matches
that depend on the input values.

For example, the right temporary
normally uses 0x3270. On a write
to the second input d, I use
0x7354. This preserves bytes
zero, one and three of d. The
last two positions already hold
c3 and d3, so selecting indices
six and seven can preserve two
more bytes on the final write.

For fixed registers the choices
can be made independently. I
compared the actual result at
every site to the maximum over
the 590 options for that half.
The table reports static counts.
The first alternative changes
only ignored bytes on writes to
the second input. The selected
version compensates in the final
permutation as well.

| Layer | Common | Ignored only | Selected |
|---|---:|---:|---:|
| L1 | 85 | 101 | 123 |
| L2 | 78 | 86 | 98 |
| L3 | 100 | 110 | 125 |
| L4 | 108 | 112 | 115 |
| Total | 371 | 409 | 461 |

This count does not measure energy.
It excludes switching in source
operands and the effect of changes
to instruction bits.

## Native comparison

Only tpow_solver.cu differs.
On CUDA 13.4.92, 61 of 63 device
bodies match PR 1239 bit for bit.
The two square bodies retain their
lengths of 4664 and 3776 instructions
at 164 and 168 registers. There
are 95 changed PRMT immediates.
Fourteen other differences are
reorderings of uniform moves.
I checked the multiset within
each sequence and verified that
the destinations are distinct
and disjoint from all sources.
No extra instructions remain
from computing the masks.

The simpler build changed 19
PRMT immediates and nothing else.
The selected build has no frames
or spills. All 1936 mixes retain
opposite parity. There are 1190
plain matrix instructions. All
63 CUDA 12.8.93 bodies match
PR 1239, including the original
two frames of 24 and 56 bytes.

## Host verification

I extracted the helper and all
call indices from the marker
version and both candidates. For
each version I compared the CUDA
12 and 13 paths, direct shifts
and the reference under undefined
behavior checks. There were
21647360 packs per version over
the 32 words in each layer and
the default path. All matched.
I also checked all sixteen switch
combinations and followed all
128 final words in each native
candidate back to byte indices
3, 7, 11 and 15. The other source
and coverage, bias, D4, dirty-buffer,
credit and progress checks match
the control.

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
