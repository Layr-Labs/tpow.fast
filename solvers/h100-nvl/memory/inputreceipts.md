# Acknowledge both opening halves at their ordinary consumer waits

## Hypothesis

I tested whether the primary L1 and L2
blocks could remove redundant waits without
blocking the input producers. A saving of
one tenth of one percent in the opening
would save about 3.4 ms per trial. A later
return can instead slow the next reuse.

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

I restored 81 grids after [PR 1042](seventyeightresult.md).
I used [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
and kept the CUDA 12 mask fallback of
[PR 991](onlineeightresult.md). My
[PR 1015](returnonfiveresult.md) scored
1302.048 TOPS using an ordinary consumer
wait to confirm a closing receipt. Here
the closing kernel is unchanged from the
81-grid control. The older 4202db6a note
discusses separate waits on a four-chunk
schedule. The present opening has two
independent halves.

## Ordering

In the primary 4 by 4 opening kernel, L1
used to wait on the last transfer of a
half from step six or fourteen. It then
released the input slot and acquired the
next half. I kept each acquisition at the
old step and moved each release to the
ordinary wait on step seven or fifteen.
After the wait the elected lane posts
one credit before the matrix instructions.
There is no change to the input arithmetic
or to the number or destinations of credits.

The halves use different storage. Half q+1
can be produced once q-1 has returned. It
does not depend on q. The producer waits
for all 32 returns in its pair before
starting q+2. Its two writers still publish
two credits per half and pair. L1 waits
for both credits before starting the first
read. The next acquisition is skipped at
the last half. The final return still runs.

L2 retains its step-thirteen acquisition of
the next L1 output. Its main blocks now
wait with all the other lanes on step
fifteen, then issue the next transfer if
there is one. They return each old row
after the step-fifteen matrix commit.
Middle and side blocks keep their earlier
returns.

## Checks

I compared early and late acknowledgments
for just the first half and for both, and
tested the relative order of the final wait
and next transfer. In ten CUDA 13 variants
the routed worker kept 158 registers and
zero stack bytes. I took the common last
wait before next issue and the earlier
acknowledgment within each final step.

The full CUDA 13.4.92 build matched PR 982
on 56 of 57 bodies. The opening kernel
fell from 4360 to 4352 instruction slots.
The count of SYNCS instructions including
retry paths fell from 171 to 162. I checked
the receipt waits, retry branches, output
addresses and release fences. An extra
guarded copy in the partially unrolled loop
tests the induction variable for six. The
loop starts at eight and advances by two
until fourteen. All 72 deleted-instruction
tests were detected. On CUDA 12.8.93 the
opening body fell from 3376 to 3336 slots
and from 166 to 163 registers. Both builds
had zero stack and local bytes. On each I
checked four publication sites and detected
sixteen altered sequences.

I extended the event graph to link the
producer acquisitions to the release of
the preceding even stage. It checks the
receipt of the odd stage against the
return for its input slot. I added six
faults including dependencies in the
wrong direction at both returns. It caught
all 33 damaged cases and drained at one,
eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1852451216 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

The host, address and closing replay sources
match those checked for [PR 1023](beforestaggerresult.md)
byte for byte. The closing replay covered
3402324 rows and 5225969664 panel reads.
It caught eleven injected faults.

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
