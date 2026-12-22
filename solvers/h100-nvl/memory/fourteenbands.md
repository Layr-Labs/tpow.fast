# Share fourteen bands of the Y3 ring and return them at step twelve

## Hypothesis

PR 1198 uses the Y3 ring to pass
the third output to the fourth
layer. At a row boundary the
reader still has four of sixteen
bands to consume when it returns
the shared region to the next
writer. Delaying the return by
two bands makes it possible to
trim 384 KiB from the working
set. This could reduce cache
pressure. It also narrows the
window in which L3 can start
writing the next row.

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
| [30727c02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51114688654) | 1305.306 | 1414.86 | 366.93 | 0.5529 |
| [b513db2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51116167156) | 1305.432 | 1411.01 | 366.84 | 0.6379 |

I retained my PR 1198. Its
last three trials averaged
1307.442 TOPS. PR 1209 changed
the early transfer of W4 and
averaged 1307.292 in those trials
despite its slightly higher
median. PR 1212 removed shared
pair loads in the projection but
averaged only 1303.360. I kept
the two early weight senders,
the original bias reads and the
earlier barrier ten in PR 1198.

I also tested the early gate on
mapped weights in PR 1213. It
measured 1305.432 with a later
mean of 1304.478. I restored the
linear closing copies.

## Layout

Only schedule.cuh differs.
I extended the even Y3 overlap
limit from twelve to fourteen
and selected fourteen. The
opening still uses ten bands.

Each band covers two panels.
For two rows, one panel spans
49152 bytes. Two views of 32
panels each can overlap by
twice the prefix. Their base
offsets differ by four panels
in the new arrangement. There
are two pairs of rows.

| Shared bands | Panel spacing | Bytes |
|---:|---:|---:|
| 8 | 16 | 4718592 |
| 10 | 12 | 4325376 |
| 12 | 8 | 3932160 |
| 14 | 4 | 3538944 |

The allocation is unchanged.
The supplemental ring is still
disjoint. The smaller span is
a working set calculation and
does not measure HBM traffic.

## Dependencies

On even visits L4 reads bands
15 down to 0. The first fourteen
therefore cover bands 2 through
15. On odd visits it reads pairs
in the order 1, 0, 3, 2 and so
on. The first fourteen cover
bands 0 through 13. Each shared
region ends at exactly this point
in its reader's order.

The issuer requests step thirteen
before the step twelve math.
After committing step twelve it
checks completion of the second
slot at phase zero. The sixteen
issuers for a row return one
credit each. Together with the
48 producer credits this permits
the next L3 epilogue to overwrite
the intersection. The reader
needs only its two private bands
for steps fourteen and fifteen.
The split transfers in the final
step stay within those bands.

## Verification

I modeled the writer taking back
the entire intersection as soon
as the return completes. I tracked
the exact panel, row and visit at
12 KiB granularity using the
schedule helpers and compared
them with independent indexing.
Each layout covered 16645 visits,
1065280 returns and 4261120 reads.
Of these, 532624 used the special
turn or split step. I detected
ten injected faults per layout.

I checked 17308160 activation
half-panels in the address test,
including the final closing visit,
and 65536 opening weight vectors.
The coverage, host, walk, dirty
buffer, credit, bias and D4 tests
matched the controls after path
normalization.

I regenerated the row graph
for the new cutoff and added
explicit checks of the issuer's
wait and the return chain. I
tested the closing graph for
34, 37, 263, 264, 265, 528, 1056,
2112 and 17160 input visits. The
full graph had 16645 regular
visits, 845041600 nodes,
1481570586 edges and 3207996
order checks. No cycles or
mismatched credits were found.
The fault runs caught 30 cases
at 264 input visits across both
exchanges.

## Native inspection

I compared the 8, 10 and 14 band
layouts against the original 12.
On CUDA 13.4.92 only the three
closing bodies differ. The square
worker has 3776, 3768, 3768 and
3776 slots respectively, 168
registers, 101 phase checks and
42 bulk or tensor copies. All
1190 plain matrix sites and all
1936 mixes at opposite parity
remain. I checked the release
after the phase check, the two
gates, W5 acquisition, drain
and return. No spills or frames.

With fourteen bands on CUDA
12.8.93, 60 of 63 bodies match.
The 24 byte opening frame remains.
The 56 byte closing frame is gone
and the closing square body falls
from 3936 to 3736 slots.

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
