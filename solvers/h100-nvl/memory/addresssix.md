# Form the L2 output address while step six runs

## Hypothesis

PR 1252 moved address formation
into the multiply for a new Y2
layout. Try this independently in
the square L2 worker on the dense
array of PR 1198. The address uses
the visit number, output quadrant,
column block and thread number.
All are known at entry. The work
can overlap the matrix pipeline
if the pointer stays in registers.

## Evidence

I recomputed all five official
rates on the 400 W H100 NVL with
CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [fdd01972](https://github.com/Layr-Labs/tpow.fast/actions/runs/51152544996) | 1306.361 | 1415.27 | 366.34 | 0.1811 |
| [564d2427](https://github.com/Layr-Labs/tpow.fast/actions/runs/51154760605) | 1303.262 | 1410.61 | 367.16 | 0.1660 |
| [f2575a5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51155809835) | 1306.390 | 1407.36 | 366.88 | 0.6454 |

The placement test by 0xChqrles
in PR 1252 reached 1306.361 at a
median 1415.27 MHz. Their paired
measurements suggest an earlier
address can help that layout. Their
initialization control also showed
why the first two trials can give
a misleading difference.

PR 1252 averaged 1306.518 on
its last three trials. My PR 1198
averaged 1307.442 and PR 1209
averaged 1307.292. I used the
former as the control here.
No virtual memory allocation or
change to initialization is needed.

## Change

Only tpow_solver.cu differs.
The square L2 specialization on
CUDA 13 forms the destination
directly after committing step
six. This is a separate step in
the peeled loop. It precedes the
even-step branch of warpgroup
two so all threads execute it
once. The register dependency
constrains the compiler. There
is no additional synchronization,
load or store in the new block.
The final eight vector stores
still use their original offsets.

The square L1 branch keeps its
original ring arithmetic. The
middle and side blocks keep
their existing destinations.
The closing pair is unchanged.

## Address check

The strip stride is 768 rows
of 4096 bytes each. The stride
product uses size_t. Quadrant
and column are decoded from
the same metadata as at the
original store. Each group of
128 threads advances 8192 bytes
within a 192-row tile.

For thread t the previous row
was 16 times floor(t / 32) plus
floor((t mod 32) / 4). Its high
part divided by 64 gives exactly
floor(t / 128). Its low six bits
are the row fed to xvec. The
column advances by two panels
per 256-channel block. The eight
addresses use the unchanged 512,
4096 and 49152 byte increments.

I extracted the new destination
expressions and the epilogue store
offsets. The host replay checked
all 17160 visits and all sixteen
columns, including the columns
assigned to narrower clusters as
an extra check. It covered four
row groups and all 384 threads.
I checked the whole 3 MiB window
for holes, duplicates and invalid
alignment and compared each
address to both PR 1198 and an
independent swizzle calculation.

The test covered 421724160 bases
and 3373793280 stores across
53980692480 bytes. All ten fault
cases failed as intended. These
included a 32-bit pointer, a bad
final visit, wrong quadrant or
column, and each store stride.
The coverage, graph, bias, D4,
dirty buffer, host schedule, walk,
credit and address checks matched
the prior controls after path
normalization and removal of the
tested address selector in the
unrelated bias check.

## Machine code

I compared three schedules in
the square opening body with CUDA
13.4.92. Slots are static positions
in the disassembly starting at zero.

| Address schedule | Registers | Slots | First L2 store |
|---|---:|---:|---:|
| Original | 164 | 4664 | 1851 |
| Step six | 165 | 4656 | 1838 |
| Step fourteen | 167 | 4656 | 1834 |
| Carried to next visit | 166 | 4664 | 1845 |

The wide multiply by 3145728
moves from slot 1809 to 1029.
The pointer pair is complete by
1032, before the final matrix
step. I chose step six for the
lower register count of the two
shorter variants. These positions
cannot measure elapsed cycles.

The compiler also rescheduled
three older opening bodies with
the front path disabled. All three
became shorter on both toolchains.
The CUDA 13 build retains 59 of
63 bodies byte for byte, 1190 plain
matrix instructions and all 1936
counted mixes at opposite source
parity. There are no frames or
spills. On CUDA 12.8.93 all 60
other bodies match PR 1198 and
the prior 24 and 56 byte frames
remain.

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
