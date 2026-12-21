# Send five slot credits from each rank in the sixteen-block clusters

## Five senders on both slots

I changed how the 16-block clusters tell
a producer that a shared-memory slot can
be filled again. I kept all row and column
peers, matrix operations, weight reuse and
the number of gates on each visit. The
new code skips the local vote only when
the rank supplies no weights on that slot.
This yields exactly five outgoing arrivals
per rank on every step.

I want to test the tradeoff between fewer
cluster arrivals and the arithmetic to map
five consecutive lanes to their destinations.
I measured the previous 693ba1e5 at 6951.537
ms. At the same operation count it would
take 13.748 ms less to clear 1305.887955 TOPS.
The 3.174 TOPS difference between the two
source-identical controls below is larger
than the gap to the threshold.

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
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [1436d078](https://github.com/Layr-Labs/tpow.fast/actions/runs/50756682787) | 1296.216 | 6989.558 | 1401.89 | 369.07 | 0.1629 |
| [4f706d97](https://github.com/Layr-Labs/tpow.fast/actions/runs/50785932425) | 1296.477 | 6988.149 | 1401.49 | 369.15 | 0.3408 |
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |
| [7a6e9332](https://github.com/Layr-Labs/tpow.fast/actions/runs/50826641927) | 1298.786 | 6975.725 | 1407.77 | 368.61 | 0.0730 |
| [e206794e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50853497764) | 1298.851 | 6975.375 | 1412.23 | 368.50 | 0.4794 |
| [c0f525ce](https://github.com/Layr-Labs/tpow.fast/actions/runs/50861219474) | 1298.710 | 6976.134 | 1405.34 | 368.62 | 0.3128 |
| [30455fe6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50862404809) | 1301.666 | 6960.293 | 1413.45 | 367.69 | 0.4328 |

The earlier 1436d078 removed all the local
votes on a fixed supplier layout. It lost
speed. The 4f706d97 change moved collection
of even slots to another warpgroup and also
lost speed. I kept the original collector and
the alternating issuers from 28d67730. The
mapping remains the one from 693ba1e5 after
7a6e9332 and c0f525ce tried changing physical
routes. The e206794e test retained the
per-rank bitset. Here the send predicate is
independent of rank.

I checked the ten source files in LotorSec’s
[PR 913](https://github.com/Layr-Labs/tpow.fast/pull/913)
against its archived manifest. Its four-lane
mapping for the eight-block case suggested
looking for a fixed set of destinations in
the larger case. I derived the following
relationships by enumerating the existing
sixteen entries in each coordinate table.

## Rank mapping

The XOR differences within each row are
0, 6, 10 and 12. Within each column they
are 0, 1, 14 and 15. The first pair in
the column stays within the current pair
of rows and the second pair crosses to
the other pair. These facts hold for every
rank. The column suppliers alternate with
the slot. The three central rows in this
table show the common three senders.

| Lane | Low row pair, rank XOR | High row pair, rank XOR | Slot |
|---:|---:|---:|---|
| 0 | 0 | 14 | 0 |
| 1 | 1 | 15 | 0 |
| 2 | 6 | 6 | Both |
| 3 | 10 | 10 | Both |
| 4 | 12 | 12 | Both |
| 5 | 14 | 0 | 1 |
| 6 | 15 | 1 | 1 |

A thread computes the address of its
destination once before the visit loop.
The first warp of group zero sends from
lanes 0 through 4 on slot zero and 2
through 6 on slot one. The unsigned
subtraction in the predicate rejects
lanes 0 and 1 on slot one. The two other
groups join the existing 96-thread gate
after their matrix waits. The central
three lanes send to the other three ranks
in the row. The outside pair covers
the current suppliers in the column.

Each active supplier receives seven
arrivals, including its own. Each inactive
one receives three from the rest of its
row. The two barrier generations for each
physical slot are initialized accordingly.
The total per cluster step is 80 arrivals
instead of 88. In a 32-grid bundle that
removes 14911232 arrivals across seven
clusters, sixteen steps per visit and
8448 opening plus 8194 closing visits.

## Why the local slot remains protected

Every external issuer that can replace
a reader's data receives a vote as before.
The only omitted destinations are local
to ranks that have no column copy for
that slot. In each of these blocks the
elected issuer is in the first warp of
group zero. This warp passes the local
gate after one warp from each group
finishes its slot reads. It cannot issue
the next transfer into the same slot
before the gate. The final projection
returns its slot only after all eight
projection operations and their wait.
The second generation still prevents
old returns from mixing with the next
turn when a weight transfer is omitted.

## Checks and limitations

I first compiled seven versions of a
destination lookup that retained every
self arrival. Each closing body needed
eight bytes of stack. With five senders,
nine of ten versions avoided that cost.
I used an unsigned interval test on the
absolute thread index and repeated the
build with the eight-band layout. The
eight-block and two-block paths keep their
own return rules.

| Kernel on CUDA 13.4.92 | Registers | Slots before | Slots after |
|---|---:|---:|---:|
| Sixteen-block opening | 159 | 4400 | 4416 |
| Sixteen-block closing | 168 | 3272 | 3288 |

This costs sixteen more instruction
slots in each of the two kernels. In
particular the opening has 154 integer
predicate comparisons against 135 in
the reference. The static code size
and the dynamic arrival count move in
opposite directions. All other 55 bodies
on CUDA 13 and all 57 on CUDA 12.8.93
are byte identical to the parent. There
is no stack frame or local allocation.
All integer tensor operations retain
saturation and 1948 and 1820 checked
multiply pairs respectively use distinct
register parity.

I extracted the actual destination function
and the send predicate for a bounds and
undefined behavior sanitized C++ test.
It checked 589824 thread cases, 1536
gates and 5120 arrivals across the active
and control paths. It caught all twelve
injected faults. The separate paired test
covered 202752 threads and caught all five
faults.

The dependency graph uses the actual
offsets and checks each recipient against
an independent row and column rule. I
tested the 1, 8 and 32 grid cases. The
largest checked 429361152 nodes in the
opening and 415472640 in the closing,
with zero cycles or count errors. The
graph detected all fifteen deliberate
faults. The shuffled panel model was
identical to the previous model. All
73101 startup cases passed.

I ran the two host vector suites and
two independent sets of 512 reference
digests. Both calculations also matched
eight standard digests, six intermediate
prefixes and three additional Rust digests.
The second calculation used the pooled
permutations for sixteen matrices. These
are offline checks. The cost of the new
routing still needs a device measurement.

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
