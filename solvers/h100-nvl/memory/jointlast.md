# Issue the next L4 transfer before a common wait on the final stage

## Hypothesis

I compared the acquisition order in
[my earlier 1301.213 TOPS trial](acquireaheadresult.md)
with the source of [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
Both hide publication work behind the last wide
matrix operations. In PR 982 the elected lane
waits for the final transfer before checking
publication. The other lanes take that wait
at step 15. The acquisition probe started a
load earlier but still waited for the transfer
before retiring step 14.

I moved the elected lane's wait to step 15
in the primary L4 blocks. I kept its check for
the next publication at step 14. The goal is
to retire and return the even slot sooner,
start the next visit's first copy and reduce
the number of paths through the final stage.
The downside is that the elected lane could
still have to wait after the copy issues.
The test needs to beat the PR 982 median by
8.615 ms to clear the current gate.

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

I kept the input sweeps, the six shared bands,
the weighted regular publication and the five
diverted closing visits from PR 982. I restored
its cumulative counters after
[the fresh-word test](freshclosingresult.md).
I kept the mask fallback of PR 991 for CUDA 12.
There are no changes to projection arithmetic
or to the host launch sequence.

## Order

The new branch selects the four by four
closing grid under CUDA 13. Only regular
readers run here. On these blocks the
elected lane already returns the shared
bands at step four after waiting for the
transfer of step five. The late release
needed by the supplemental readers is
unchanged.

At step 14 the issuing lane still requests
step 15 in slot one. It waits for step 14
and commits the wide matrix group. If there
is a next visit, the elected lane acquires
its publication and executes the proxy
fence. The return for slot zero still
requires all three groups to finish reading
that slot. In particular group two can
commit step 15 before it returns step 14.

The issuer requests the next activation in
slot zero only after observing the required
returns. All lanes now execute the same wait
for slot one at phase one before they use
it for step 15. The wait remains on the
last visit even though there is no next
transfer. The first projection weight copy
and the last release of slot one remain
after their original matrix dependencies.

## Checks

I tried five orderings in reduced builds.
All used 166 registers with zero stack.
There were 118, 119, 119, 120 and 123
instruction slots respectively between
the final wide instruction of step 14 and
the first of step 15. I kept the first.

The full CUDA 13.4.92 build changed one of
the 57 bodies. The closing body shrank from
3256 to 3240 instruction slots and retained
166 registers. The same interval shrank
from 128 to 118 slots, with two static
phase checks instead of three. I checked
the phase register, barrier addresses,
branch destinations and retry. The check
caught all 24 instruction mutations and
14 changed branches. These counts do not
measure elapsed cycles.

The four compiled publication sites passed
on both CUDA 13.4.92 and 12.8.93, including
16 negative tests per build. Both builds
use zero stack and local bytes.

The dependency walk checks that all groups
observe the odd stage, that the next request
depends on the preceding publication and
return of the even stage, and that the
issuing group waits after the request.
The model drained at one, eight and 81
grids. All 31 injected errors were caught.
The largest run checked 1327424 regular
final steps and 1327360 next requests.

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
