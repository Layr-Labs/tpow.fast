# Return opening credit once per cluster row at the following input request

## Hypothesis

Input returns can contend on two words for
each half of a visit. If combining them saves
0.1% of the opening time, that would save
about 3.4 ms per trial. The risk is that
stronger ordering across the cluster and
later acknowledgment may cost more than the
global operations they remove.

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

I used the 81-grid schedule of PR 982. I
reverted the [rotating pair](rotatingpairsresult.md).
[PR 994](rowofreturnsresult.md) combined closing
credits using a slot barrier. There the
closing reads end at a different point in
the visit. On the input side I kept the early
waits based on [PR 1045](inputreceiptsresult.md).

## Ordering

Each of 64 first-layer blocks waits for step
7 at step 6 and for step 15 at step 14. It
also acquires its next input when one exists.
For each nonfinal half the next input may be
published without waiting for the current
half. The producer waits for the current half
before writing the one after that.

The three other blocks in each logical row
use a cluster release on the even stage. The
existing group rendezvous precedes the peer
arrivals. One block per row, chosen by the
physical rank bits 2 and 3 both being zero,
acquires the row at the next step 8 or 0
request. The slot is always 2 and its old
parity is 1. Its issuer has also completed
its own receipt. It adds four to the previous
half's counter. The initial request has no
return and the last half keeps the direct
add of one. Each row pair still totals 32.

This replaces 2737152 global additions by
684272 grouped and 64 direct additions per
full opening. There are 2052864 peer block
releases with the stronger scope. I discarded
a local prototype that applied the same
fence on the second layer. There was no
device timing of that prototype.

## Checks

CUDA 13.4.92 matched 56 of 57 bodies against
PR 982. Only the main opening body changed.
It went from 4360 to 4432 instruction slots,
keeping 158 registers. I checked the guard,
group rendezvous, GPU fences, slot wait,
retry paths, two adds of four and the final
direct return. The check caught 42 deleted
instructions.

CUDA 12.8.93 keeps the original ungrouped
receipt path. Compared with PR 982 its main
opening body rose from 166 to 168 registers
and 3376 to 3400 slots. I use the existing
CUDA 12 closing fallback with no frame. All
bodies had zero stack and local bytes on
both toolkits. On each I checked four output
publication sites and caught 16 mutations.

I extracted the row predicate, scope, index
and counter address from the source. I replayed
the ranks, row masks, phases, peer arrivals and
final direct returns. Seven faults were caught.
The event graph caught 32 faults at one grid
and drained for both pairs at one and eight.
I also ran the changed opening at 81 grids.
It covered 1088188928 events, 1856214912 edges
and 4105344 ordered uses without mismatches
or cycles. It checks dependency order. Hardware
progress still requires testing on the device.

The host and address replay sources match
[PR 1023](beforestaggerresult.md) byte for byte.
The independent small pair
model covered 202752 cases and detected five
errors. I checked 73101 admission cases.

The host simulator covered 1290813 calls, including
391911 online starts and 445630 replays. The
address replay checked 56111616 hidden tiles,
1795571712 panel reads and all 1026432 projections
and deferred readbacks in a full batch. The two
tests caught four and ten injected errors.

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
