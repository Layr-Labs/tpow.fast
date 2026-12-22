# Alternate full activation and weight panel transfers in the primary L3 blocks

## Hypothesis

Each original large cluster asks all 16
blocks to multicast activations. Eight of
them also send weights on an ordinary step.
I want to try 16 requests in total on that
step. The number of bytes stays constant.
This also reduces the required returns.
Even a quarter watt saved on average would
be useful at the 400 W board limit. The risk
is a longer activation transfer or extra
scheduling cost in the sending warp.

I changed only the L3 work of the three large
clusters that feed L4. The projection makes
L4 a likely constraint on their joint rate.
That gives L3 a better chance of absorbing
some additional latency. The other four
large clusters keep their original protocol.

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

I used dadon’s [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
plus the CUDA 12 mask fallback from
[PR 991](onlineeightresult.md) as the control.

I also reviewed three of my earlier tests
on the same GPU. The fixed assignment
ca4edc28 scored 1252.872 TOPS. The
[alternating assignment](swappingrolesresult.md)
4fd7dbff reached 1252.877 TOPS. It skipped
some releases and adjusted the phase when W
survived. In [520e8e06](constantreturns.md)
I kept three remote returns by transferring
one line even when retaining a weight panel.
That run reached 1255.931 TOPS. These are
older workers. I used the different protocols
to choose what to test here.

## Addressing

Let r and c be the logical row and column of a
block in the 4 by 4 route. The weight slot is
the XOR of the low bit of r and bit one of c.
In this slot the block supplies a 32 KiB weight
panel to column c. The other bit of r chooses
the panel. In the other slot it supplies a 24
KiB activation panel to row r. The low bit of
c chooses this panel. Every adjacent physical
rank pair has one block in each role.

At a fixed r, two values of c produce the
activation role. These have opposite low bits.
Conversely at fixed c, the weight role occurs
at two values of r with opposite high bits.
Thus all four panels are supplied exactly once
to each block. The input addresses, destination
offsets and eviction priorities for each operand
match the old layout. The same route now uses
a single multicast instruction at each issue
site. I tested four role mappings and two ways
of issuing a single request.

## Retirement

A block supplying W receives one other W panel
and two X panels. Its remote destinations for
returns are the physical rank XOR 14, 6 and
12. A block supplying X returns to rank XOR
10, 1 and 15. The first warp of each of the
three warpgroups still retires its reads before
the sender passes the local 96-thread gate.
Three lanes of warp zero report completion to
the remote suppliers. Threads 0 through 2 do
this for slot zero and 3 through 5 for slot one.

The first two steps after a turn preserve the
two weight panels in each slot. A weight
supplier makes no copy then. It still waits
for the previous use and still receives the
three returns for the new use. Each slot
alternates between two distinct empty barriers.
Therefore an early return from the new use goes
to the other barrier even if the supplier has
yet to process a late return from the old use.
Both barriers have count three and the phase
flips after each pair of uses of a slot. The
last two stages have no subsequent overwrite.

## Full 81-grid closing pair

I counted the transfers in all 48 modified
blocks over 20741 visits each. These counts
exclude the unchanged bias copies. Returns
include local arrivals in the control.

| Count | Prior | Candidate |
|---|---:|---:|
| Activation multicasts | 15929088 | 7964544 |
| Weight multicasts | 6969024 | 6969024 |
| Return arrivals | 79645440 | 47787264 |
| Activation source bytes | 195736633344 | 195736633344 |
| Weight source bytes | 228360978432 | 228360978432 |

I extracted the request calculations into a
host replay, including the receiver masks,
offsets, byte counts and policies. I compared
each received panel to an independent row,
column and visit calculation. The check covered
63716352 uses, including 3982080 retained uses.
The first version of the test checked return
counts. Swapping the two slots survived that
test, so I added the identities of the senders
for each waiting block. The stronger check
caught all ten injected faults.

## Other checks

I compared all 57 kernel bodies on CUDA 13.4.92.
Only the primary closing kernel changed. It
went from 3256 to 3264 slots and from 166 to
168 registers. The number of static bulk copy
instructions there decreased from 35 to 24.
There were no spills or stack use on 13.4.92
or 12.8.93. CUDA 12 keeps the original routing
in both paths.

On CUDA 13 I traced the bias loads through the
projection operands. I detected 264 injected
changes. I also checked all 128 reset writes
and 16 projection reductions in the main
closing disassembly of each build, detecting
144 individual omissions each. Four publication
sites per compiler passed, with all 16 injected
errors caught per build.

The unchanged strip replay matched 3402324 rows,
54447552 publications, 54437184 receipts
and 5225969664 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1797134250 | 3997500 |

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
