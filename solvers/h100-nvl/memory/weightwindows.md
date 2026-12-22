# Place both closing weight matrices using pairs of interleaved eight-plane panels

## Hypothesis

PR 1198 combined the bias lifetimes
of PR 1177 with a release before
the projection request. My best
median in PR 1181 placed the last
two weights on the side where each
matrix is consumed, at the cost of
fewer retained bias pairs. The
question here is whether the same
placement can coexist with the
longer lifetimes in PR 1198.

## Measurements used

I checked the five rates for each
worker on the 400 W H100 NVL with
driver 595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e236f57c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51163899334) | 1304.985 | 1409.80 | 367.36 | 0.2465 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [36319656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51168407714) | 1303.167 | 1406.96 | 367.82 | 0.4270 |

The final three rates of PR 1181
averaged 1305.835. PR 1198 reached
1307.442 by the same calculation.
This is a reason to keep the latter
as the control. PR 1266 spread a
closing panel across four pages.
PR 1273 addressed the opening. I
used the original PR 1198 opening
and a single page for each closing
panel. All these differences can
include clock and run variation.

## Placement

I reused the plane spacing from
my PR 1267. I restored the original
output layout and 65 grids. Here
the object is a 32 KiB panel in
each of W3 and W4. Each panel has
eight consecutive 4 KiB planes in
the original packed order.

There are sixteen columns and 32
panel indices. Give each column
sixteen 512 KiB intervals. In the
interval for index p divided by
two, use blocks 2 and 44 as the
starts for even and odd p. Count
in units of 4 KiB and step by ten
blocks between planes.

| Start | Eight blocks before choosing the role |
|---:|---|
| 2 | 2, 12, 22, 32, 42, 52, 62, 72 |
| 44 | 44, 54, 64, 74, 84, 94, 104, 114 |

Within an interval the first row
has parity one under the 0x0ab000
address model and the second has
parity zero. Adding one block
inverts every bit of the parity
sequence. The two rows and their
neighbors occupy different residues
modulo ten. The maximum block is
115 of 128, even for the last pair.

The original sampler measures one
phase per 2 MiB page. I use four
32 MiB slabs after the opening
weights. A word per column holds
all 32 slot choices. The slot for
role zero compensates the measured
phase, interval parity and parity
of the appropriate row. The second
role takes its complement. A wrong
phase estimate exchanges two valid
addresses and can only hurt locality.

## Transfer

The tensor view has byte dimensions
128 by 320 by 12 by 256. The three
strides are 128, 40960 and 524288.
Each full box spans 128 by 32 by
eight by one. The second coordinate
selects block two or four plus the
slot. The third begins at plane
zero or four. Thus the odd panel
starts at block four plus four
steps of ten.

I kept the same dispatch for the
two halves at the end of L4. Half
boxes have four planes each. The
second half advances by four more
steps. Both halves finish within
plane eleven. The credit counts,
shared addresses and bytes per
transfer stay fixed.

## Compiler

The version with four early bias
pairs in the narrow kernel spilled
84 bytes of writes and 100 bytes
of reads on CUDA 13.4.92. A single
panel per interval had the same
problem. Shortening just the L3
lifetime did not remove the frame.

I kept two early pairs in the
narrow kernel and made its column
and panel operands local to the
issue site with an empty register
constraint. The shared loads still
supply the other pairs. The square
and middle kernels keep all the
parent preloads and lifetimes.

The 64 device bodies have no frames,
spills or C751 warnings. Compared
with PR 1198, 56 of 63 common bodies
match byte for byte. Four have only
31 constant address relocations in
total. I verified the only other
changes were the three closing
kernels and a new packer. All 1190
matrix instructions keep their
plain form and all 1936 mixes have
opposite source parity. I checked
the square gate at slot 3077, W5 at
3094 and the L4 drain at 3108. Six
disassembly mutations were detected.

| Closing group | Slots before | Slots after | Registers after |
|---|---:|---:|---:|
| Square | 3776 | 3872 | 168 |
| Middle | 2136 | 2192 | 155 |
| Narrow | 4896 | 5224 | 162 |

The possible loss is the extra
address work and larger footprint.
This requires a measured comparison
against the linear layout.

## Checking

I extracted the actual address
expressions, box dimensions and
packing expressions. I compared
them to an independent parity and
block model using four phase sets,
including a pattern and its inverse.
All 8388608 vectors agreed. All
32768 plane checks selected the
intended parity in the model. The
1572864 transfer lines covered
full boxes and both last halves.
The exclusive bound was 134168576
bytes of 134217728. All eleven
address mutations failed a check.

The bias model checked 3263082496
words over 50985664 visits on the
two toolkit paths. The generated
walk, host, dirty data, coverage,
credit and both dependency graph
models matched the tested versions.
The full opening and closing graphs
had 873238080 and 845041600 nodes
and drained without a mismatch.
I reran the gate checks across 45
schedules and caught 51 faults.

CUDA 12.8.93 keeps the linear path
and the 24 and 56 byte frames of
the parent.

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
