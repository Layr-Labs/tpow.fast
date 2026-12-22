# Place packed rows between the projection ring and the supplemental rows

## Hypothesis

The four-strip output buffer of
0xChqrles uses a second allocation
for packed data. It already leaves
a large empty interval between
the ring and the supplemental rows.
Use that gap for the packed rows.
At the same time fix the four
new register pairs with identical
parity that I found in PR 1251.

## Evidence

I recomputed all five official
rates for each control on the
400 W H100 NVL with CUDA 13.4
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [ea5a52d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51148490561) | 1305.839 | 1408.78 | 366.86 | 0.1813 |
| [d61e7b95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51149982594) | 1304.193 | 1409.59 | 367.39 | 0.2892 |
| [c7264430](https://github.com/Layr-Labs/tpow.fast/actions/runs/51151818388) | 1304.708 | 1405.34 | 367.36 | 0.7407 |

PR 1251 by this account averaged
1308.188 on the first two measured
trials and 1302.651 on the last
three. The original four-strip
entry by 0xChqrles averaged
1306.109 over its last three
and my PR 1198 averaged 1307.442.
The four-strip approach has not
yet beaten the original storage
scheme. The new comparison keeps
the explicit synchronization from
PR 1251 and targets the launch
allocation and conversion costs.

## Address proof

Let r be the number of regular
strips and p the number assigned
to the side pair. The existing
allocation contains 823680 units
of 2048 bytes each. A full strip
of 48 units therefore uses 96 KiB.
The regular buffer occupies the
first four strips. The p side
strips begin at strip r, so they
are in their original positions.
Only the prefix of r minus three
regular strips is converted early.
Each packed strip takes 24 KiB.

In units of 24 KiB the packed
region runs from 16 to r plus 13
exclusive. The side interval starts
at 4r. The inequality r + 13 <= 4r
holds for r at least five. All
launchable lengths have at least
33 regular strips. I check the
bound and the owner of the
allocation before the clear kernel.

The first packed element now starts
393216 bytes into the main array.
The full input allocation stays
available when a standalone launch
needs an uncompressed result. The
new code removes a separate
421724160 byte allocation. It
leaves the size of every transfer
the same as in PR 1251.

## Bias placement

I found the four new IMADs in
PR 1251 reading R8 through R11
and R12 through R15 in the same
order. I interchanged the two
neighbors of each bias pair
when loading the shared copy
once per square L3 block. The
four products now read the bias
in the order y, x, w, z. Each
uses its original value because
the pair exchange is its own
inverse. The first 32 threads
write distinct shared words
before the initial cluster
barrier. I removed the extra
block barrier that immediately
preceded it. The regular L3
product keeps its original bias
in bank zero.

The reduction handoff from PR
1251 stays in place. Eleven warps
arrive after the reductions and
warp zero joins before returning
the following Y3 reader credit.
That orders the previous L4 writes
before the load in L3. The clear
still precedes the publication
that permits reuse four strips
later.

## Verification

I checked the packed extent and
both adjacent intervals for every
length from one to 823680. This
includes the standalone case for
the first 1584 lengths, which
does not use the packed area.
I exercised the memory layout
with the two arrays sharing
one backing allocation and an
end guard of 128 words. I checked
the head bias permutation against
the natural column order.

I tested 103626240 clear lines
across the 515 packet counts.
Ten end-to-end address replays
covered 430731264 paired positions,
215181312 early conversions and
221989248 graph reads. The full
deferred case also covered all
105431040 words. All eighteen
injected errors were caught,
including an overlap, missing
bias exchange, damaged final bias
word and out-of-range slot.

I regenerated and compared the
coverage, address walk, bias and
handoff tests. All four programs
match PR 1251 byte for byte. The
largest graph checked 846106880
events and 1487961882 dependencies.
The only source difference is in
tpow_solver.cu.

## Compiler check

On CUDA 13.4.92 only the square
closing body differs from PR 1251.
The compiler emits 3856 instructions
and uses 168 registers there. All
1940 counted mixes now read opposite
source parity. All 1190 plain matrix
instructions remain. The 64 device
bodies have no frames or spills.
On CUDA 12.8.93 all 63 bodies match
PR 1251 including the existing
24 and 56 byte frames.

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
