# Return Y3 credit from the normal step-five wait in the primary L4 blocks

## Hypothesis

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
It returns the six overlapping bands from the
first warp of each regular L4 block. The elected
lane checks the arrival of step five during
step four, then joins the usual step-five check
like every lane. The first check is useful only
for sending an earlier receipt.

Here I tested a single check with the same
receipt count and same physical overlap.
The credit is delayed until the elected lane
has committed the step-five group. The goal
is to remove one divergent wait and its retry
loop without delaying the next writer past
its reuse deadline.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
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
| [2a7a617b](https://github.com/Layr-Labs/tpow.fast/actions/runs/50936801043) | 1302.517 | 6955.747 | 1408.58 | 367.67 | 0.5386 |
| [24756608](https://github.com/Layr-Labs/tpow.fast/actions/runs/50941425537) | 1296.053 | 6990.434 | 1399.66 | 369.66 | 0.2929 |
| [f4e59ca7](https://github.com/Layr-Labs/tpow.fast/actions/runs/50943367677) | 1297.705 | 6981.538 | 1405.14 | 368.89 | 0.2210 |
| [115fe2b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50945002905) | 1300.219 | 6968.036 | 1407.57 | 368.34 | 0.6007 |
| [5499de5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50946698956) | 1300.095 | 6968.703 | 1409.19 | 368.15 | 0.4930 |
| [08f82aab](https://github.com/Layr-Labs/tpow.fast/actions/runs/50948305181) | 1300.930 | 6964.228 | 1409.19 | 368.06 | 0.2536 |
| [adac9a99](https://github.com/Layr-Labs/tpow.fast/actions/runs/50951315519) | 1301.027 | 6963.710 | 1410.61 | 367.56 | 0.2084 |
| [96840cd8](https://github.com/Layr-Labs/tpow.fast/pull/1007) | 1301.907 | 6959.004 | 1419.12 | 367.46 | 0.4397 |
| [1d4e216d](https://github.com/Layr-Labs/tpow.fast/pull/1010) | 1300.060 | 6968.892 | 1406.96 | 368.42 | 0.0811 |
| [d2a16de4](https://github.com/Layr-Labs/tpow.fast/pull/1012) | 1300.500 | 6966.532 | 1412.23 | 367.86 | 0.1712 |
| [dcba54b8](https://github.com/Layr-Labs/tpow.fast/pull/1013) | 1301.444 | 6961.479 | 1418.11 | 367.23 | 0.5691 |

My [cluster row return](rowofreturnsresult.md)
had one representative issue four credits.
It ran at 1297.705 TOPS. I retained the original
one-credit releases for every block here.
[My PR 1013](jointlastresult.md) combined the
two static waits for the last transfer. It
measured 1301.444 TOPS. I restored that part of
the loop to PR 982 to isolate this earlier change.
The opening and all host logic follow PR 982.
I kept the previous CUDA 12 mask fallback.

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
the producer observes 64 counts for a
complete visit. The producer's check is
still at step 14. The supplemental readers
are unchanged and the last transfer still
has its original separate wait.

## Checks

I compared six reduced builds. I tried the
credit before the first wide matrix operation
of step five, at commit and at retirement,
both with and without the common final wait
from PR 1013. Those with the original final
wait used 166 registers and 3248 instruction
slots. I chose the commit point so the wide
matrix operations are already in flight
when the credit issues.

The full CUDA 13.4.92 build changed one of
the 57 bodies. That body retained 166
registers. It has 3248 instruction slots
compared with 3256 for PR 982. I checked
the actual wait, retry, predicate for
step five, eight wide operations, commit
and release sequence. I tested 28 damaged
sequences and caught all of them.

Both CUDA 13.4.92 and CUDA 12.8.93 builds
have zero stack and local bytes. On each I
checked four compiled publication sites and
rejected all sixteen negative controls.

The dependency walk checks the sixth
arrival and the step-six request before
the credit. It still checks that publication
and release precede any reuse, and that
each physical transfer has the necessary
returns. All 30 damaged cases were detected
and the intact graphs drained at one, eight
and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1843593946 | 3997500 |

The independent replay checked 3402324
closing rows including 54447552 publications,
54437184 receipts and 5225969664 panel
reads. It caught eleven injected faults.

The independent small pair
model covered 202752 cases and detected five
errors. I checked 73101 admission cases.

The host and address replay sources matched
those checked in PR 1012 byte for byte.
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
