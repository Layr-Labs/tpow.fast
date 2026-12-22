# Return only the activation slots across the projection boundary

## Hypothesis

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
Each of its 64 regular projection blocks reads
two activation panels and two weight panels per
matrix step. Steps 14 and 15 leave their weights
in place for steps zero and one of the next visit.
The new requests replace just the activations.

In the routed path I kept all three notifications
to the other blocks on the same input row for
these last two steps. The two lanes for weight
issuers stay idle. This changes 80 notifications
per block visit to 76. Over 20741 regular visits
at 81 grids, the count falls from 106193920 to
100884224, including local notifications. A row
can now start its next input copy without waiting
for blocks on other rows to finish their projection.
It still needs its own local gate and all remote
activation readers.

The parent needs 8.615 ms less time to reach the
current promotion threshold. Fewer signals and
shorter waits could help the last two transfers
but might change the rate at which rows reach
the following full transfers.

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

My [earlier separate return](activationreturnresult.md)
used two additional barriers and changed both
ordinary and projection kernels. It reached
1255.690 TOPS against a 1261.065 control. I
used a different assignment here to keep the
existing four barriers and limit the change
to the routed closing path. I restored the
independent global returns after PR 994 and
the parent's 32-bit reductions after PR 996.

## Reuse and phases

Each physical slot has one barrier for normal
returns and one for the end of the visit.
On CUDA 13, the normal return lanes remain
zero through four on slot zero and two through
six on slot one. In either case lanes two,
three and four cover exactly the three other
ranks on the row. They alone signal the
second pair on steps 14 and 15. The first
warp waits for the other two warpgroups at
the original 96-thread gate. For step 15,
the projection has also retired at this point.

There are seven ordinary returns and one last
return per slot per visit. If the visit is i and
the requested step is t, the expected phase
is the low bit of i XOR floor(t/2) XOR 1.
For steps zero and one the selected barrier
belongs to the preceding visit. The first
visit skips these two waits. Steps two and
three see the first ordinary return of visit
i. Each successive pair flips that phase.

Every ordinary overwrite still requires
clearance from the full set of readers.
The first two new steps read both retained
weight panels before clearing them for steps
two and three. Their local readiness follows
the full transfers on steps 14 and 15. In
particular, the return of a retained weight
cannot reach the ordinary barrier before that
issuer consumes the previous ordinary phase.
The last two activation notifications have
their own pair so there is no intervening
weight notification on those barriers.

## Schedule checks

I extracted the row and column maps, lane
tests, wait bank and phase expression into
a separate order checker. Across lengths one
through 81 it checked 13609134 phase selections.
For eight visits it tracked exact predecessor
sets of the requests, received data and group
completions in one cluster. There were 9728
notifications. The 9472 with a preceding
use of the same barrier all followed the
issuer's successful wait. I checked 2016
local gates, 8064 X and 3584 W dependencies
and 448 uses across a retained weight boundary.
I corrected the event numbering in this checker
so requests on every rank precede that step's
received-data nodes. It caught all twelve
injected errors after the correction.

The larger dependency walk checks individual
warpgroups, the release of the previous slot
from group two, projection waits, publication
and reuse of both activation rings. At one grid
all 27 damaged cases failed. The one, eight
and 81-grid clean runs drained.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1840939290 | 3997500 |

The six-band counter and address replay is
unchanged from PR 996. Through length 81
it checked 3402324 rows and 5225969664
panel reads. The test detected eleven
injected errors.

## Compiled paths

I built the ten PR 982 solver sources as the
control. CUDA 13.4.92 changes only one of
the 57 bodies. The regular closing kernel
uses 166 registers and grows from 3256 to
3264 instruction slots. I verified the counts,
addresses, arrival predicates and retirement
instructions against the compiled code. The
checker rejected 43 damaged sequences.
CUDA 12.8.93 keeps the original return schedule
and PR 991's mask permutations. It matches
all 57 bodies from the CUDA 12 build of PR 994
and 55 of 57 bodies in PR 982. Both candidate
builds have zero stack and local bytes.

I checked the four compiled weighted publication
sites on each build and caught 16 incorrect
sequences per build. The independent small pair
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
