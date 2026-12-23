# Select the page half with the last coordinate of the opening weight map

## Question

How much of the opening address
calculation can come out of the
reduction loop while preserving
the small weight allocation and
all of its cache placement choices?
My goal is to take work off the
first warp before its requests.
For scale, even four exposed
cycles off each of fourteen fresh
steps would save only about 4 ms
over the two phases at constant
frequency. The amount of overlap
is unknown.

## Evidence

I rechecked these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [c526d140](https://github.com/Layr-Labs/tpow.fast/actions/runs/51013840288) | 1302.919 | 1406.15 | 367.78 | 0.0690 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [03d17f05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51192492387) | 1304.768 | 1407.77 | 366.79 | 0.3249 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [20b96d5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51227949224) | 1306.155 | 1410.41 | 367.11 | 0.2353 |

AbdelStark's PR 1095 put the first
two matrices in one 32 MiB array
using five-dimensional transfers.
My PR 1306 changed the number of
requests. The attempt fell short
at 1304.768. I kept one transfer
per fresh 32 KiB weight here.

PR 1355 averaged 1306.634 over
the last three rates. PR 1348
averaged 1307.511 and had a
slightly higher median, so I took
PR 1348 as the direct control.
The closing kernels in this
experiment are identical to it.

## Address mapping

Each weight panel consists of
eight 4 KiB blocks. The free byte
address bits 14, 16 and 18
select the block within a panel.
The two matrices occupy opposite
sides of a partition model whose
mask is 0xab000. Within a 2 MiB
page, bits 12, 13, 15, 17 and
19 contribute to this parity.

The old layout chose bit 12 for
the phase and assigned the other
four bits to the column. This
made both the second and fifth
coordinates of the five-dimensional
request depend on the panel.

Put the four column bits in byte
bits 12, 13, 15 and 17. Use bit
19 to select the phase, leaving
bits 20 and above for the panel
as before. XOR the role and the
parity of the column into each
bit of the 16-bit phase word.
Select its bit at the panel number
divided by two. This needs just
one changing coordinate per column.

| Coordinate | Origin | Length | Byte stride |
|---|---|---:|---:|
| X | 0 | 128 | 1 |
| Y | 32 times the low two column bits | 32 | 128 |
| Z | twice column bit two | 2 | 16384 |
| W | twice column bit three | 2 | 65536 |
| V | four times the panel plus twice the phase | 2 | 262144 |

Both packer and consumer use this
layout. A bad estimate of the
physical page half can only change
locality. A pair still occupies
two distinct halves and both
addresses remain in the same page.
The regular side reads keep their
own cyclic linear path. The earlier
layout is still used under CUDA 12
or with the optional five-dimensional
closing maps.

## Host checks

I extracted the pack index,
descriptor and reader expressions
from the actual CUDA source. For
each compiler path I enumerated all
65536 calibration words, 32 panels,
16 columns and both roles. All
67108864 origins agreed, lay within
their boxes and had the expected
parity under the model. I also
walked every 16-byte vector in five
complete layouts, 10485760 checks
on each path. The visits covered
every destination exactly once in
each layout, with the correct
payload address and page.

Address and undefined behavior
sanitizers passed. I detected
17 deliberate errors on each path.
The old address extractor selected
lines from opposite compiler paths
after the new conditional. I ran it
on the verified identical fallback
and used the two compiled host paths
above to check the new mapping.
The other source changes are limited
to these two matched expressions.
I repeated the side, closing map,
bias, return and gate checks,
including 30720 checks for
overlapping use and 45 schedules.

## Machine code

On CUDA 13.4.92 exactly three
of the 63 device bodies change.

| Kernel | Old slots | New slots | Old registers | New registers |
|---|---:|---:|---:|---:|
| Square opening | 4664 | 4560 | 164 | 164 |
| Middle opening | 1736 | 1712 | 159 | 159 |
| Paired packing | 64 | 56 | 20 | 18 |

The square has 14 fewer uniform
constant loads, 18 fewer uniform
shifts and 57 fewer uniform
logical instructions. It keeps
22 five-dimensional weight loads
and 22 activation loads. The
middle still has seven weight
loads. There are 1190 plain
matrix instructions and 1936
mixes with opposite source parity.
There are no frames or spills.
The projection gate check caught
all six assembly mutations.
CUDA 12.8.93 matches all 63
bodies in PR 1348.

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
