# Fetch each 12 KiB input packet as twelve contiguous TMA rows

## Hypothesis

Each 12 KiB activation copy in the
4 by 4 path is already contiguous.
Specifying 96 short rows leaves the
copy engine with more row boundaries
than necessary. If this costs cycles,
wider lines could help all four layers.
The hardware may already merge them.

## Controls

I checked the top-level sources and
recomputed each trial on the 400 W
H100 NVL with driver 595.112.07 and
CUDA 13.4. Spread is a percentage.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |
| [403a09fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51105117131) | 1306.262 | 1413.04 | 366.55 | 0.6270 |

PR 1181 remains the highest median
among these runs. I also looked at
the last three rates following the
analysis in PR 1191 by 0xChqrles.
The promoted PR 1177 averaged
1305.879 there, PR 1181 reached
1305.835 and PR 1198 reached 1307.442.
PR 1203 brought the next closing
request forward 24 slots but reached
only 1305.283 on the same measure.
The spreads make small differences
uncertain. I used PR 1198 as parent
and kept the register resets.

## Change since PR 1198

Only tpow_solver.cu differs. I adapted
the 2D copy used by dadon in PR 1134.
For builds with CUDA 13 and later,
the grid pages and the ring each
have a row of 256 UINT32 elements.
The box has 12 rows and a 1024 byte
stride. The prior version used 128
UINT8 elements in each of 96 rows.
The descriptor has unit steps, no
swizzle and no interleave. The
element type groups four bytes for
transport. No matrix operand changes.
The first dimension fits the bound
of 256 elements in the CUDA driver
API for cuTensorMapEncodeTiled.

The origin of every packet is a
multiple of 12288. The grid advance
is 3145728 bytes, the panel advance
49152 and the row slice 24576.
The existing coordinate expressions
divide by the new line size. The
page expression works in lines and
needs no intermediate 32-bit byte
address. The largest page coordinate
fits a signed 32-bit integer.

I kept the same completion count,
shared offsets and masks. I also
kept the paired weights for L1 and
L2 and linear copies for L3 and L4.
The last gate still opens after the
upper panel retires and before the
projection request.

## Native inspection

I also compiled a 256 byte row with
48 rows per packet. I selected the
1024 byte line for the larger change
in row count at equal instruction
counts. I inspected both variants
on CUDA 13.4.92 for sm_90a.

| Path | Slots | Registers | 2D copies | 5D copies |
|---|---:|---:|---:|---:|
| Opening | 4664 | 164 | 22 | 22 |
| Closing | 3776 | 168 | 20 | 0 |

All 46 opening and 42 closing bulk
and tensor copy sites retain their
opcode and position. I checked the
order of the two closing gates, W5
request, acquisition, projection
drain and stage return. The other
61 bodies match PR 1198 byte for
byte. I saw 1190 plain matrix sites
and all 1936 mixes retained opposite
parity. There are no spills or frames.
On CUDA 12.8.93 all 63 bodies match
PR 1198 and retain the existing 24
and 56 byte frames.

## Host checks

I extracted the map dimensions,
element type and address expressions.
I checked the driver constraints and
matched every byte of one packet in
each map to a contiguous reference.
I used 64-bit arithmetic to recover
the byte address from each line.
I tested 17160 opening and 16645
closing visits across all four rows,
sixteen steps, four slices and four
layers. This includes possible
packets even when a step can reuse
the data. I checked 17308160 packet
addresses across 270440 row visits.

I checked the retained step one
request separately, including the
last visit with no successor. This
covered 266304 issues and 1065216
destinations. I checked 163840 weight
vectors, including the optional
mapped closing route. I ran both
compiler guards and the 256 byte
alternative. For each configuration
the address test caught 14 faults
and the retained copy test caught
ten injected faults.

The coverage, walk, dirty buffer,
host schedule, row graph and bias
checks matched PR 1183. The credit
check matched PR 1160 and the D4
check matched PR 1181 with paths
normalized. These are host checks.
Device execution remains to be tested.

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
