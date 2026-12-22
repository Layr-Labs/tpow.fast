# Return only row credits when the next visit keeps its weight panels

## Hypothesis

The last two steps of the routed
L1, L2 and L3 matrix products read
weights that stay in shared memory
for the next visit. The next two
transfers overwrite just activations.
Do we need to wait for every other
weight reader before writing those
activations?

## Evidence

I matched the top-level sources to
the manifests and recomputed all five
rates from each public archive. These
are H100 NVL measurements with CUDA
13.4, driver 595.112.07 and the 400 W
setting. Each job used its own seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [1c3c04f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085775905) | 1304.978 | 1409.80 | 367.49 | 0.2979 |
| [5de0f3a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51086566822) | 1305.550 | 1410.00 | 367.50 | 0.2765 |

I used my PR 1181 unchanged except
for the final two sets of credit
returns. Its median took 3.377 ms
less than the assignment variant
in PR 1185. It also took 11.148 ms
less than my three-pair L4 policy in
PR 1187. I compared the ten
files in dumbjack's PR 1186 with my
PR 1184. It restored 512 ns producer
retries, added the same delay for
the Y1 writer and adopted the earlier
packed CPU launch and targets of
PR 1179. Its median trailed PR 1184
by 1.632 TOPS. I retained the CPU
settings, immediate Y1 retries,
strip adjustment, mapped weights
and eight retained L3 pairs of PR 1181.

## Counts

I rechecked the local ordering from
[my earlier six and three test](squarereturnsresult.md)
and the destination masks from
[the five-sender test](fivearrivalsresult.md).
A routed square has sixteen blocks.
The three activation peers have ranks
obtained by XOR with 6, 10 and 12.
The two weight destinations depend
on the row and physical slot. A
weight issuer receives seven counts,
including its own, and the other
blocks receive three.

On steps 14 and 15 I drop the two
weight destinations. Every rank
sends only to its three activation
peers. A rank receiving seven counts
still receives all seven. Its peer
at XOR 6 sends five, the others one
each. A rank receiving three gets
one from each peer. XOR 6 preserves
the logical row, so sender and
receiver agree about the weight role.

I used the count operand of
[mbarrier.arrive](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-arrive)
with the existing cluster address and
release semantics. The count of five
is safe only when all four weight
dependencies have disappeared. It
keeps the normal phase sequence and
the original barrier initialization.

There are now 76 sends per block over
sixteen steps in these bodies, down
from 80. The number of counted credits
is the same. This is a five percent
cut in sends for these visits. It
does not measure a change in runtime.

## Safety argument

Step 14 shares its physical slot with
step zero and step 15 with step one.
The panel index on alternating visits
uses XOR 14. Both weight panels remain
in place and the tile has a fixed
column. No new weight transfer uses
that slot before step two or three.
All blocks on the same row still
receive every activation multicast.

The first warp of each of the three
warpgroups joins gate six or seven
after its reads of the corresponding
slot. For group two the return of
the even slot happens after issuing
the odd group and waiting for the
even group. As before, only warp zero
waits at this local gate. The issuer
in that warp cannot replace its own
input before all local readers finish.

The next weight transfer waits for
the ordinary full returns from steps
zero and one. Their readers must have
also consumed steps 14 and 15. For
each return barrier, sends from one
generation and the next are four
steps apart. Before sending the next
one, a reader has received a transfer
from the issuer either two steps after
the previous return or four steps
after it. Both require the issuer to
have acquired the previous generation.
In particular, step zero consumes the
weight last transferred at 14 and
step two consumes a new weight.

I kept the normal exit join. I made
no change to L4, which reuses shared
space during the projection, or to
mid, narrow, fallback or CUDA 12 code.

## Checks

I extracted the routing functions,
count expression and transfer helper.
I checked the lane comparisons and
local gates against the assembly and
independently derived every reader
set from logical row and column
coordinates. I tracked slot contents,
weights, senders, barrier versions
and wait parity. I varied the arrival
order and tested fourteen visit lengths
from zero through 17160. All fifteen
injected faults were caught.

| Host test | Count |
|---|---:|
| Cluster steps | 825936 |
| Ready reads | 13214976 |
| Acquired return phases | 13214560 |
| Sent arrivals | 62771136 |
| Counted credits | 66074880 |

I regenerated both dependency graphs,
removed the outgoing weight waits
only on the two reused slots and
tested the original thirty faulty
graphs at 264 visits. Every fault
triggered the intended check. At full
length both graphs were acyclic with
no count errors. I checked 3294528
ordered uses in the opening and
3207828 in the closing pair. Eleven
other generated tests matched PR 1145.
The bias and individual credit sources
matched PR 1181.

## Build

In CUDA 13.4.92, 62 of 64 bodies matched
PR 1181 bit for bit. The square opening
body went from 4664 to 4712 slots and
the square closing body from 3888 to
3904. They retained 164 and 168 registers
respectively. There are no spills or
frames. All 1190 matrix sites retained
saturation and all 1936 mixes retained
opposite register parity.

I checked the nine counted arrival
sites including the separate paths
for the even slot, both local barriers,
the 96-thread gate and the three-lane
predicate. My checks caught 27 changes
to the decoded instructions. CUDA
12.8.93 kept the original 64 bodies,
including its three existing frames
totaling 128 bytes.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
