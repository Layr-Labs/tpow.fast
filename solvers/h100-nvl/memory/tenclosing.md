# Return Y3 at step eight on the early release worker

## Hypothesis

PR 1214 reduced the live span
of Y3 by 384 KiB and added two
steps of waiting at the handoff.
It lost 12.742 TOPS. I am testing
the other side of the trade.
If we can save 100 cycles per
closing visit, 16645 visits at
1410 MHz would save 1.18 ms
per full launch. The risk is
extra cache pressure on W3 and
W4 from a larger buffer.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e188a0f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51117641749) | 1294.661 | 1421.76 | 369.07 | 0.4307 |
| [c16725d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51118415168) | 1306.319 | 1410.00 | 367.16 | 0.3294 |
| [cf493ff7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51119292840) | 1305.977 | 1407.77 | 367.26 | 0.1555 |

PR 1198 averaged 1307.442 TOPS
over the last three trials. The
higher medians in PR 1181 and
PR 1209 came with lower means
of 1305.835 and 1307.292 in
those trials.

The last three trials of PR 1214
averaged 1294.030, also well below
PR 1198. PR 1216 left the closing
exchange alone and reduced the
opening span by 384 KiB. That
run averaged 1306.754 in the
last three trials. I retained
the ten opening bands, early
barrier ten and two senders for
the upper weight panel used in
PR 1198.

## Geometry

Only schedule.cuh differs from
PR 1198. For CUDA 13 I selected
ten bands in the closing overlap.
The neighboring 32-panel views
share twenty panels. Each panel
in two rows spans 49152 bytes
with two 12288 byte slices per
row. The second pair of rows now
starts 44 panels after the first.
Neither the allocation nor the
supplemental region changes.

| Shared bands | Panel spacing | Bytes |
|---:|---:|---:|
| 8 | 16 | 4718592 |
| 10 | 12 | 4325376 |
| 12 | 8 | 3932160 |
| 14 | 4 | 3538944 |

## Safety of the handoff

The L4 reader starts on the low
address view on even visits and
uses bands 15 down to 0. The
overlap is exactly bands 6 to 15.
On odd visits the high address
view is read in pairs starting
1, 0, 3, 2. Bands 0 through 9
are the overlap and they are the
first ten in the actual order.

The issuer requests step nine
before starting the math for
step eight. After committing
that math it waits for slot one
at phase zero. The sixteen
issuers per row return one
credit each, combining with the
48 producer publications to
permit L3 to reuse the row.
The old reader still has six
private bands. The early split
of the final copy does not use
an overlapping address.

## Checks

I ran a separate overwrite model
with L3 writing the entire next
view immediately on return. The
model tracks visit, panel, row
and offset using the schedule
helpers and independent indexing
at 12 KiB granularity. I checked
the original twelve and the new
ten with 16645 visits, 1065280
returns and 4261120 reads each.
Of these 532624 used the special
turn or split step. With ten
bands the next view overwrote
2663040 half panels. Ten injected
faults per layout were caught.

I regenerated the closing graph
for the new return with explicit
checks on completion of the
issuer wait and both sides of
the return. I tested 34, 37,
263, 264, 265, 528, 1056, 2112
and 17160 input visits. The
last case covered 16645 regular
visits, 845041600 events,
1481570586 edges and 3207996
order checks. No cycles or
mismatched credits. The fault
runs caught 30 cases across both
exchanges at 264 input visits.

A separate address test checked
17308160 activation half-panels
and 65536 opening weight vectors.
The coverage, host, walk, dirty
buffer, credit, bias and D4 tests
matched the controls after path
normalization.

## Native inspection

On CUDA 13.4.92 only the three
closing bodies differ. The square
worker has 3768 slots, down from
3776. It keeps 168 registers,
101 phase checks and 42 bulk or
tensor copies. I checked the
return after the slot one wait,
both closing gates, W5 acquisition,
drain and stage release. All 1190
plain matrix sites and all 1936
mixes at opposite parity remain.
No spills or frames.

With ten bands on CUDA 12.8.93
the closing frame increased to
64 bytes from 56. I kept twelve
in that toolkit and recompiled
on both. All 63 CUDA 12 bodies
match PR 1198 and all 63 CUDA
13 bodies match the original
ten band test.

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
