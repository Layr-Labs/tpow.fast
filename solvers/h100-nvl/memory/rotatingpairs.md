# Rotate supplemental column pairs to retain four weight panels at each row boundary

## Hypothesis

I tested whether reusing 128 KiB per block at
each supplemental row boundary can reduce
transfer power or waiting on the side path.
Only four blocks benefit. A fraction of a
TOPS is plausible if the effect is limited
to total traffic. If a pair controls the end
of the batch, a timing change could be larger.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of the first two controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [17efbef4](https://github.com/Layr-Labs/tpow.fast/pull/988) | 1300.294 | 6967.634 | 1408.18 | 367.98 | 0.5039 |

I used [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
plus the CUDA 12 mask fallback of
[PR 991](onlineeightresult.md). I isolated
the change from the reset partition in
[PR 1047](eightybeforeresult.md) by restoring
the original 32 early resets.

Dadon’s [PR 1044](https://github.com/Layr-Labs/tpow.fast/pull/1044)
reversed the supplemental direction on alternate
rows. Its median was 1300.829 TOPS. I matched
the public run metadata and recomputed the
five trial rates. Its [108-grid follow-up](https://github.com/Layr-Labs/tpow.fast/pull/1046)
differed only in the grid setting in the ten
solver files and measured 1296.959 TOPS.

I also checked the public weight layout. The
older code in [PR 1041](https://github.com/Layr-Labs/tpow.fast/pull/1041)
added the low eight row bits to both the
panel origin and the within-panel address.
A host replay over all 1048576 vector addresses
gave 1044480 mismatches, including 1020 outside
the 16 MiB buffer. That PR failed without a
score. The PR 1044 correction and the PR 982
layout used here both gave a bijection with
zero mismatches.

## Schedule

For supplemental row r, visit j within the
row, and local rank f in zero or one, I use
the column 2 times ((r - j) modulo 8) plus f.
Each row cycles backwards through all eight
pairs. Its last pair is (r + 1) modulo 8,
exactly the first pair of the next row. Over
eight rows every column pair sees a turn.

Both stages retain their final two weight
panels until the next visit. The existing
exclusive-or with 14 maps steps 14 and 15
to zero and one across the turn. The L4
exclusive-or with 30 on panel indices also
preserves the match. Each new row replaces
both input stages. Within a row L3 retains
both input stages and L4 retains only the
first. The projection transfer used the
last 8192 bytes of the other input panel.
Neither retained weight stage overlaps it.
The normal bias load at step two still runs
on every supplemental visit.

All 16 column assignments occur once per row.
The L3 write, both sets of weight and bias
loads, L4 projection weights and the optional
prefetch use the same column function. Row
numbers, readiness counters, reduction
destinations and digest order do not change.

An 81-grid batch has 2572 supplemental rows.
Each of 2571 turns saves two 65536-byte
weight transfers in each of four blocks.
This removes 1347944448 requested bytes.
The difference in actual HBM traffic requires
a separate measurement.

## Checks

I compiled six alternatives including forward
rotation, alternating direction and optional
bias reuse. I kept backward rotation with
the original bias loading. CUDA 13.4.92
matched 56 of 57 kernel bodies against PR 982.
The supplemental body rose from 160 to 161
registers and from 4776 to 4816 instruction
slots. CUDA 12.8.93 kept 168 registers on
that path. Both builds had zero stack and
local bytes. I checked four publication
sites and caught sixteen altered sequences
on each.

I extracted both supplemental transfer plans
and replayed every length from one to 81 grids.
Across 3348864 visits and 53581824 steps I
checked 836568 retained stages. The test
checked the contents of both inputs, both
weights, both bias banks, the projection
scratch range and the expected transfer
byte count. It rejected fourteen damaged
cases.

The updated address replay used an independent
column formula and checked 56111616 hidden
tiles, 1795571712 panel reads and all 1026432
projections and deferred readbacks in a full
batch. It detected ten injected errors.
The event graph checked each supplemental
edge with and without weight retention. Each
weight transfer was local to its issuing
block, so the set of inter-block dependencies
is unchanged. The graph caught all 27 damaged
cases, drained both paths at one and eight
grids and drained the closing path at 81 grids.
The latter had 1052989312 events, 1844921370
edges and 3997500 ordered uses.

The host and physical replay sources match
the control checked for [PR 1023](beforestaggerresult.md)
byte for byte. The host simulator covered
1290813 calls and detected four faults.
The closing replay checked 3402324 rows and
5225969664 panel reads. It detected eleven
faults. The independent small pair model
covered 202752 cases and caught five errors.
I checked 73101 admission cases.

The arithmetic check interpreted the vector loads
and stores as ordinary copies with the same
addresses and order. The second run exercised
the three output paths of the D4 layout with
shuffled disjoint quads and all eight orientations.
I checked 1048576 channel positions and caught
three corrupted placements. This checks how a
permutation is used. It does not simulate the
GPU auction. I matched 512 digests on both paths,
eight standard cases, six activation prefixes and
three additional Rust digests.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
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
