# Compute the first activation line once per regular L3 visit

## Measurement and question

My PR 1392 recorded 1308.885 TOPS at 1412.84 MHz.
One of its five measured trials reached the required
rate. The other four missed it. The median was 21.165 ms
too long. Its last three trials averaged 1306.107, below
the 1307.124 for my earlier PR 1376 and the 1307.098
for PR 1391. The change to grouped pages is still worth
examining, especially the part that enlarged the CUDA 13
closing kernel from 3792 to 4040 instruction slots.

I checked the ten top-level files and the rates on the
three submissions of PR 1380. The virtual layout from
0xChqrles uses a sequence of 64 pages per handle and
takes one of two 4 KiB positions for each plane. Their
earlier PR 1265 hoisted an invariant part of the store
calculation. A useful property of the regular read is
that its row, page and the identity of the elected
thread are the same for all sixteen steps. Only the
panel changes. This test takes the layout, source
split and ring of PR 1392 as given. It changes how the
regular L3 issuer forms its input coordinate.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |

## Calculation

Use 128-byte lines for the coordinate. The start of
each group of six handles, the plane offset, and the
offset of the page within the handle are all multiples
of 16384 lines. The strip's low bit occupies bit 13,
the row uses bits 11 and 12 and the fixed panel half
uses bit 7. These fields do not overlap. The group
of three planes is also fixed for one sender.

For an even strip the moving panel bits are the low
bit of the step in bit 6 and the three upper bits
of the step in bits 8 through 10. For the selected
home mask the variable contribution to bit 5 is the
parity of line bits 6, 8 and 10. Those come from
step bits 0, 1 and 3. The other contribution to bit
5 comes from fixed fields and the probe result.
For an odd strip the schedule changes the step by
xor with 14. This flips bits 8, 9 and 10 of the
line. Two of these three bits participate in the
parity, so the parity contribution is unchanged.

At step zero I compute the original home line for
the fixed half, add the aligned handle and plane
offsets and apply the 0x700 turn on odd strips.
The change from that line to the one at step t is

~~~
((t & 1) << 6) | ((t >> 1) << 8) | (parity(t & 11) << 5)
~~~

The issuer combines the two words with xor before
waiting for the free stage. The first call is for
visit zero and step zero if any visits exist.
Each in-visit call requests the next step. At step
fifteen the issuer starts a new visit only if one
exists. The election is outside the loop. Thus the
only thread reading the saved line is the one which
set it. There is no additional inter-thread state.

I limited this to the two regular four-row shapes
under CUDA 13 with the original reuse mode and mask.
The supplemental workers have a different sequence
of columns. They keep the direct calculation. The
activation stores, descriptors, copy sizes, deadlines
for reuse, weight transfers and all arithmetic on
the dot products stay as in PR 1392.

## Independent checks

I extracted the new calculation, the original one
and the transfer schedule. I compared the addresses
with both the earlier request and an independent
byte calculation for each plane in the transfer.
The latter uses groups of 128 strips, the position
of each strip inside a handle and 4 KiB positions
within a strip. I tested four rows, four senders in
the square shape and two in the middle shape. The
seven phase patterns included zero, all ones,
alternating bits and four generated tables.

The fifteen lengths included zero, a single visit,
both sides of group boundaries, the full regular
length and the allocation bound. The sanitized run
checked 2520 walks, 5467728 visits, 87483648 requests
and 349934592 individual planes. The largest starting
line was 506920928. The test checked the entire last
plane against the allocation bound. All thirteen
changes to the initialization, field selection,
phase and step update were detected. I compared the
full source against PR 1392 after removing the new
branch and correcting the page comment.

## Compiler checks

I also built a version that recalculated the step
zero line on each request. The CUDA 13 square and
middle closing kernels had 3920 and 2176 slots.
Saving the line gave 3808 and 2000, compared with
4040 and 2224 before this test. Register counts
rose from 167 to 168 and from 155 to 156. Both lost
seven population counts, and the square and middle
lost eighteen and seventeen register-to-uniform
transfers respectively. These are static counts.
The runtime cost depends on overlap with other work.

With ten early bias pairs the compiler again produced
a 16-byte frame with 16 spill bytes in each direction.
I kept nine. All 63 other CUDA 13.4.92 device bodies
match PR 1392 exactly. There are 1190 plain matrix
instructions and no spills or frame. I compared the
matrix, transfer, synchronization and global access
instruction counts by opcode on the two changed
bodies. The release and exchange checks detected
six and sixteen injected errors. All 64 CUDA 12.8.93
bodies are identical to PR 1392 including the 80
bytes of frame in the square opening kernel.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
