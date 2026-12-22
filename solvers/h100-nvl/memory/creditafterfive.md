# Use the step-five arrival with the 32-count closing handoff

## Hypothesis

I tested the receipt for the twelve shared
panels in the primary L4 path of
[dadon's PR 1049](https://github.com/Layr-Labs/tpow.fast/pull/1049).
It forces the issuer to wait for step five
during step four. Using the normal wait one
step later might save 10 to 30 exposed cycles
per visit, below 2 ms over the closing path.
This can also delay the writer if it reaches
its credit wait before the reader is ready.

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
| [6301711e](https://github.com/Layr-Labs/tpow.fast/pull/1015) | 1302.048 | 6958.249 | 1413.85 | 367.59 | 0.6973 |
| [6dfa9dc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50982800224) | 1302.843 | 6954.005 | 1411.82 | 367.28 | 0.9200 |

I checked all eleven top-level files of PR 1049
against the archive. I omitted its unused
parc4_perm.cuh.orig backup and built the ten
active files. I recomputed the measured trials
at 1308.404, 1303.234, 1302.774, 1296.418 and
1302.843 TOPS. Only the first cleared the gate.

My [PR 1015](returnonfiveresult.md) used the same
receipt timing with a three-credit writer.
That worker also has a different number of
closing visits, a different projection offset,
and no table of route bytes. I took the regular
opening path of PR 1049, dropping my
[grouped returns](inputrowpostsresult.md).

## Order

The new check applies to routed four by
four L4 blocks under CUDA 13. In each of
the first six steps the transfer at step
t copies two panels. Only those twelve
panels can alias the next writer's data.
The even visit reads panels 30 and 31,
28 and 29, down through 20 and 21.
The odd visit reads pairs starting at
2, 0, 6, 4, 10 and 8.

The original step-four check waits for
the copy into slot one at phase zero.
The normal wait at step five uses the
same slot and phase. Step six has
already been requested in slot zero.
The elected lane adds a credit after
committing the eight step-five matrix
instructions. All subsequent use of
the completed copy is from shared memory.
The original slot release still waits
for the readers of that shared memory.

All sixteen readers return a credit and
the producer observes 32 counts for a
complete visit. The producer's check is
still at step 14. The supplemental readers
are unchanged and the last transfer still
has its original separate wait.
A full closing run assigns six extra visits
to each regular block, leaving 20742 regular
visits and 20544 on the supplemental pair.
The counter advances by 16 single posts
on the write side, then 16 on the read side,
including the final visit.

## Checks

I compared three issue points on CUDA 13.4.92.
Placing the credit at commit kept 163 registers
and removed eight instruction slots. Issuing it
at retirement cost one more register. Only the
primary closing worker changed in the full
CUDA 13 build. Its length fell from 3040 to
3032 slots. I checked the step predicate, lane,
wait, retry, eight wide operations and release.
The test caught 29 instruction mutations.

The CUDA 12.8.93 control had 32 and 40 stack
bytes in the primary live workers. I tried
seven alternate lowerings. Unrolling the
fallback L12 and L3 loops by two instead of
four removed both frames. Nine bodies changed
on that compiler. All 57 bodies on each toolkit
have zero stack and local bytes. On each I
checked eight publication sites and caught 32
mutations. Both reset and reduction replays
caught 144 damaged sequences. On CUDA 13 I
checked all 128 accumulator inputs and 32 bias
pairs, including the eight pairs loaded after
the last wide group. The check caught all 264
mutations on each of the control and candidate.

The dependency test models a weighted opening
post as one completed block. It caught 30
injected faults at one grid. The clean graphs
drained at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188992 | 1861004880 | 4105344 |
| Closing | 1053040128 | 1843607386 | 3997668 |

I replayed 608256 routing cases covering the
four-by-four and both narrow paths. I caught
eight address faults. The closing replay covered
3401844 rows and 5225232384 panel reads for the
81 possible grid counts. It caught eleven errors.
The host simulation source matches PR 1023.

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

I also repeated the 512-output check with
sixteen explicit partial sums per final dot
product, starting each at 0x2c000. I verified
the accumulated displacement before applying
the corresponding bias correction, including
the wrap in unsigned 32-bit arithmetic.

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
