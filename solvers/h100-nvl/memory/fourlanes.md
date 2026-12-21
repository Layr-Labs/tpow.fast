# Use four consecutive XOR offsets for the eight-block slot return

## Move the row peer to lane three

This measurement tests a change in the
eight-block clusters of my 693ba1e5
worker. They use the same return policy
in the second and third hidden layers.
The first warp of one group sends the
returns on behalf of all three groups.
The original version derived a destination
bitset from the physical rank and tested
one bit per lane. Only four destinations
can ever be needed, and at most three
are needed at once.

I learned the four-destination reduction
from LotorSec’s [PR 913](https://github.com/Layr-Labs/tpow.fast/pull/913).
I use a different assignment to remove
the nibble lookup. Four consecutive lane
numbers plus one give the four XOR offsets.
The other 28 lanes reach the same local
barrier and never issue a remote arrival.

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
| [ed301a5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50815722500) | 1295.219 | 6994.940 | 1396.42 | 369.41 | 0.6353 |
| [e206794e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50853497764) | 1298.851 | 6975.375 | 1412.23 | 368.50 | 0.4794 |
| [61dac8f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50857828660) | 1298.142 | 6979.185 | 1402.30 | 369.05 | 0.3206 |
| [9f0d2ead](https://github.com/Layr-Labs/tpow.fast/actions/runs/50859371488) | 1299.470 | 6972.055 | 1405.74 | 368.84 | 0.5946 |
| [30455fe6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50862404809) | 1301.666 | 6960.293 | 1413.45 | 367.69 | 0.4328 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |

I checked all ten solver sources against
the archived manifests for PRs 905, 908
and 913. The third of these combined the
activation address change in PR 908 with
the four-destination return. The gain of
2.196 TOPS over PR 908 comes with 7.71 MHz
more clock and fits within the 3.174 TOPS
difference between the two runs with the
same control sources at the top. I carried
over the return idea alone. My own earlier
ed301a5e changed which ranks supplied the
weights. My e206794e changed how the large
cluster tests its mask. Both lost speed.
I retained the mapping of 693ba1e5 and
its eight shared bands exactly.

I then checked LotorSec’s
[PR 917](https://github.com/Layr-Labs/tpow.fast/pull/917).
Its ten sources match my first of four
compiler probes apart from one comment.
With just the four-lane change on 9e74cfee
it scored 1303.227 TOPS, 0.078 below my
best. I recalculated the five measured
trials and verified 7182 clean audits.
The fastest trial reached 1308.249 TOPS.
The two tests of the middle return make
this a useful direction to measure. There
is no assurance the different lane order
and earlier activation returns add up.

I also checked the public source of
[PR 922](https://github.com/Layr-Labs/tpow.fast/pull/922)
while it was pending. It combines the
table order in PR 917 with the layout
in 693ba1e5. I compared ten files. The
differences from this submission are
confined to the four-lane mask, the two
destination expressions and their comments.
I used no timing from that pending run.

## Why these masks work

Rank bits zero and one encode the row.
Bit two encodes the column. On slot zero
only rows zero and one supply weights,
and on slot one only rows two and three
supply weights. Each rank needs to signal
the other member of its row and the remote
suppliers in its column. The sender excludes
itself and returns no more than one vote to
any peer.

| Lane | XOR offset | Peer | When this lane sends |
|---:|---:|---|---|
| 0 | 1 | Other row of the same pair | Own pair supplies weights |
| 1 | 2 | Same low bit, opposite pair | Other pair supplies weights |
| 2 | 3 | Other low bit, opposite pair | Other pair supplies weights |
| 3 | 4 | Same row, opposite column | Both slots |

This gives masks 0x9 and 0xe.
An active supplier receives a total of
four remote arrivals, one across the
row and three along the column. The
inactive supplier receives one from
across the row. The original code
initializes both generations of the
empty barrier with precisely these
counts. Neither the 96-thread gate
nor its relationship to the last matrix
read changes. Each rank issues its next
transfer only after all the original
consumers of the slot have retired.

## Compiler and verification

I compared four lane assignments with
the twelve-band layout of 9e74cfee.
In that comparison, LotorSec’s order of
4, 1, 2, 3 and two other table orders
each used 1648 instruction slots in
the middle opening kernel. Addition
gave 1640. All four had 2144 in the
closing kernel. I repeated the selected
change on the eight-band parent.

| Active body on CUDA 13.4.92 | Registers | Slots before | Slots after | Shift instructions before and after |
|---|---:|---:|---:|---:|
| Eight-block opening | 156 | 1648 | 1640 | 107 to 97 |
| Eight-block closing | 154 | 2176 | 2144 | 144 to 123 |

Shifts here include both uniform and
ordinary SHF instructions. There are
also fewer three-input logical instructions,
112 to 101 and 150 to 125 respectively.
These are static counts. They include
instructions on different branches and
do not establish a timing gain.

The remaining 55 bodies on CUDA 13 and
all 57 on CUDA 12.8.93 are byte identical
to the parent. Both full builds have zero
frame and local storage. All 1948 and 1820
checked multiply pairs use opposite register
parity and all integer tensor instructions
retain saturation.

I compiled the actual mapping expressions
in a host test with bounds and undefined
behavior sanitizers. Across 589824 thread
cases I checked 1536 local gates and 5376
arrivals, including controls for the other
paths. All twelve injected errors
were detected. I separately tested the
unchanged two-block return on 202752
threads and caught all five faults.

I extracted the new destination logic
for a dependency graph of the two product
pairs. It checks every recipient against
the corresponding row or active column
supplier and validates totals separately.
The 1, 8 and 32 grid cases had no count
mismatches or cycles. The largest completed
429361152 nodes in the opening and 415472640
in the closing. All fifteen negative cases
were detected. The shuffled panel model
was unchanged. The admission test passed
73101 cases.

I verified two sets of 512 reference
digests, eight standard inputs, six
activation prefixes and three additional
Rust digests for each calculation. The
second check used the pooled order for
sixteen matrices. All operations and host
scheduling match the parent.

The median of 693ba1e5 was 6951.537 ms.
A 13.748 ms reduction would meet the
1305.887955 TOPS gate at this leaderboard
snapshot. This change only touches eight
of 132 blocks. It would need to remove
an exposed delay or reduce power enough
to benefit the rest of the machine.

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
