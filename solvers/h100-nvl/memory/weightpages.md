# Place the final two weight matrices on pages with a common phase

## Hypothesis

Each square CTA reads 32 different
panels of the same column over and
over. A per-panel placement table
adds a dependency to every address.
Can all panels of the same column
use one offset and still put their
weights near the consuming half
of the chip?

I use the closing pair from my
PR 1280 and its PR 1198 schedule.
The two weight matrices now get
a small separate page allocation.
The hot path has no per-panel
phase selection. The goal is to
retain the locality of PR 1181
and the early projection signal
of PR 1198 without an extra
dependent load at each step.
More widely spaced runs may
still hurt delivery.

## Evidence

I recomputed all five official
rates per entry on the 400 W
H100 NVL with driver 595.112.07
and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [4f3f386d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51163117324) | 1305.988 | 1416.69 | 366.08 | 0.1997 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [466cee9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51172484040) | 1300.940 | 1410.61 | 367.91 | 0.2340 |
| [49c2bf15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51173891603) | 1304.337 | 1407.36 | 367.44 | 0.1731 |
| [07c1a452](https://github.com/Layr-Labs/tpow.fast/actions/runs/51175569048) | 1303.009 | 1405.34 | 367.44 | 0.5215 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [7907808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51197026755) | 1305.536 | 1407.16 | 367.54 | 0.2199 |
| [12a72da2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51199583570) | 1305.099 | 1406.35 | 366.94 | 0.4249 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [e6958704](https://github.com/Layr-Labs/tpow.fast/actions/runs/51201195038) | 1305.664 | 1408.58 | 367.22 | 0.3548 |

PR 1317 put the intermediate
activation on 44352 separate
pages. It took more than nine
seconds per setup and the final
three trials averaged 1303.340.
I dropped those changes. Here
I use 65 grids and ordinary
activation storage. Only the
closing weights change location.

## Selecting pages

The page allocation uses the
driver calls in 0xChqrles PR 1265.
I first map 128 independent 2 MiB
pages. I sample 16 pages per call
with the same latency measurement
used to place the opening weights.
The model assigns opposite parity
values to the two cache halves.

At least 64 pages have the same
preferred parity. After all samples
have completed, I unmap every page.
I map 64 pages of the majority
kind back to consecutive addresses
and release the handle references.
The mappings of the selected pages
stay live. The [driver](https://docs.nvidia.com/cuda/cuda-driver-api/cuda_driver_api/group__CUDA__VA.html)
allows outstanding mappings to
outlive their handle references.

If the virtual mapping is unavailable,
the same layout works in an ordinary
128 MiB buffer. Incorrect classification
can affect timing. No logical elements
share storage even if all the page
labels are wrong.

## Four runs per panel

Each of the 32 panels uses a pair
of pages for both layers. The first
page covers columns zero through
seven and the second covers eight
through fifteen. Each column has
two offsets in units of 4 KiB.

| Parity | Starting blocks |
|---|---|
| 0 | 97, 101, 107, 227, 233, 237, 353, 357 |
| 1 | 99, 105, 109, 225, 229, 235, 355, 361 |

I took the adjacent 4 KiB blocks
of equal parity from toufic0710
PR 1273 and searched for positions
that keep the same parity across
four runs. For each starting block
I take two blocks there and two
more at each of the displacements
16, 32 and 48. All eight have the
same parity under 0x0ab000.

The column and role select a
16-bit line number. Its low nine
bits give the 128-byte row in a
64 KiB interval. Its high bits give
the interval. The fourth coordinate
is the panel itself. Full transfers
take all four runs. The two halves
of the last layer-four transfer
use the first or the last two.
The step counts, shared destinations
and reader returns match PR 1198.

## Checks

I extracted the page manager from
the source and tested it with
a mock driver and address and
undefined behavior sanitizers.
The mock checked 2064 successful
runs across every count of each
page type and 452 failures or
early returns. I verified the live
mappings after releasing handles,
the cleanup of temporary mappings
and the handling of partial state.

I independently enumerated the
offsets. Over both choices of
preferred parity I checked 4194304
packed vectors, 16384 blocks and
786432 tensor lines including the
split reads. The highest exclusive
byte offset was 133804032 of
134217728. Every box stayed within
its dimensions. I checked the
strides against the
[tensor map requirements](https://docs.nvidia.com/cuda/cuda-driver-api/group__CUDA__TENSOR__MEMORY.html). Eleven deliberate
address faults were detected.

I matched coverage, scheduling,
bias and credit tests to the parent
and reran the gate model over 45
schedules. All 51 injected faults
and five separate return faults
were caught. The mock cannot
measure hardware locality.

## Generated code

CUDA 13.4.92 has no frames or spills.
The square closing code has 3744
slots versus 3776 in PR 1198 and
3784 in PR 1280. The narrow closing
code grows from 4896 to 5048. The
square uses 168 registers. All 1190
matrix instructions match in type
and order per kernel. I checked all
1936 mixes for opposite input
parity and the projection gate
for arrival after barrier three
and before the W5 load.

The CUDA 13 build adds one packer.
Of 63 common device bodies 56
match byte for byte, four differ
only in 31 relocated references
to the opening phase, and three
have the new requests. CUDA 12.8.93
retains the original linear reads
and all 63 bodies from PR 1198.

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
