# Seed sixteen independent reset vectors in the second opening bias bank

## Hypothesis

Each thread in the square opening
kernel resets 128 accumulators
while converting the preceding
tile. Half of those resets are
expressed as vector loads. All
sixteen loads use the same address.
On the current compiler only one
survives in each of the two paths.
The rest become register copies.
Give each load its own address to
keep the vector moves independent
and let the assembler interleave
them with the conversions.

## Comparisons

These are official H100 NVL runs
under the 400 W setting with CUDA
13.4 and driver 595.112.07. I
compared the sources and recalculated
all five rates from the archives.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [66e92b8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51146711050) | 1305.546 | 1409.59 | 366.91 | 0.1169 |
| [601b8934](https://github.com/Layr-Labs/tpow.fast/actions/runs/51147796448) | 1306.415 | 1409.59 | 366.23 | 0.4516 |

My PR 1198 is the direct control.
The last three trials averaged
1307.442 TOPS. PR 1245 moved a
collector and averaged 1305.846.
PR 1246 by toufic0710 weighted
three returns on the two retained
slots and averaged 1305.390 on
its own branch. I kept all of
PR 1198's return traffic and
the single issuer.

In PR 1110 dadon identified the
common load. That entry used 32
volatile loads along with other
changes. My PR 1202 tested eight
volatile loads per conversion on
L1 through L3 and averaged
1305.864 on the last three trials.
Here I use ordinary shared loads
with different addresses, leaving
the number and positions of the
source operations on both opening
layers the same as PR 1198.

## Storage

Only tpow_solver.cu differs. The
new template argument defaults to
zero. Only the CUDA 13 square
opening passes sixteen. Each of
the first sixteen threads writes
one aligned vector of four copies
of 0x002a8000. This happens once
before the initial cluster barrier.
All uses are ordinary shared
accesses after that barrier.

The two stages and their counters
occupy the first 229440 bytes. The
first bias bank occupies the next
1024 bytes. The reset vectors
occupy bytes 230464 through 230719
within the second bias bank. The
allocation stays at 231520 bytes.

Both the tensor copy and the bias
reader select bank zero on this
path. Only a supplemental rank
with M equal to one could alternate
banks. These blocks have M and N
equal to four throughout. The
supplemental path, other opening
routes, L3 and L4 retain the old
address after the head barrier.

In group g and even substep j the
vector index is 4g plus j divided
by two. Each group writes four
words at 32g plus 4j. Odd substeps
keep the two pairs of register
resets. Every lane uses the same
aligned row at a given instruction.

## Native alternatives

A matrix load from the original
address still collapsed to one
instruction per conversion. It
kept all 4664 static instructions
in the opening kernel. Using it
on the other routes also caused
spills. I discarded both variants.

For independent addresses I
compiled three alternatives with
CUDA 13.4.92. All used 164
registers in the opening kernel.

| Vectors | Static instructions | LDS.128 per path | Longest uninterrupted run |
|---|---:|---:|---:|
| Original | 4664 | 1 | 1 |
| 8 | 4616 | 8 | 1 |
| 16 | 4568 | 16 | 1 |
| 32 | 4472 | 32 | 30 |

Using 32 loads in place of all
resets produced a long sequence
of adjacent loads. I selected
sixteen to preserve interleaving.
The two paths issue their sixteen
loads across spans of 185 and
156 instructions. I checked every
offset in the assembly and the
destination registers R24 through
R144 in steps of eight, four words
per load. There are 96 fewer static
instructions. Any change in time
also depends on shared throughput.

## Validation

A host replay extracted the address
expressions, guards and the layout.
I checked the reset value, 32
walking bits, zero, all ones and
33 random patterns. The replay
covered both compiler branches
and both routing choices for all
384 threads, with 128 decisions
per thread. Each alternative
passed 13369344 checks, including
1671168 reads from bank one in
the selected build. All sixteen
injected faults failed in each
variant. The coverage, progress,
D4, credit, address, bias and
dirty-buffer checks match their
controls after isolating the
reset statements.

The other 62 device bodies match
PR 1198 byte for byte on CUDA 13.
All 1936 mixes retain opposite
register parity. There are 1190
plain matrix instructions, no
frames and no spills. All 63
bodies match PR 1198 on CUDA 12,
including the existing 24 and
56 byte frames.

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
