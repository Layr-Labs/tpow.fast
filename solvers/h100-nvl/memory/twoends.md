# Use both ends of a partial four-row group to choose the last channel

## A different decision at the last position

In the [pooled ordering](pooledrowsresult.md)
I checked the selection algorithm in
[dadon's PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880)
separately from its bundle graphs and
changes to the middle clusters. It scored
transitions between adjacent channels at
the first three positions but assigned
no cost to the fourth-to-first transition.
In my CPU simulation the three internal
edges saved 239.73, 202.54 and 235.80 bits
on average. The final edge saved 0.23 bits.

There is good reason to question whether
this omission matters. The transition was
measured in [section 9.3 of the hardware notes](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md)
but received a smaller coefficient than
the other three. akki-rock05 tested it
in f3729622 with a different greedy order
on one extension per chain and obtained
1296.805 TOPS. That result did not establish
a speedup. I wanted to check it in an
algorithm where each chain still has eight
choices at this stage. This gives it a
chance to recover a different path in the
last extension. It also makes that extension
more expensive.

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

I verified the ten sources and official
benchmark archive of the last entry.
My starting point for the matrix loops
is 8f1f10ea. I leave all of its matrix
kernels, memory assignments, host policy
and admissions unchanged. The persistent
setup of the first two identical sources
is the timing control for the old greedy
algorithm. Their 3.174 TOPS difference
is a warning about interpreting one run.

## What changes in the selection

The matrix of byte distances is already
available. At the final position, each
warp fetches the row for the first member
of its own partial group as well as that
for the third member. Both vectors are
aligned to 16 bytes. The base is a multiple
of 4096 and the vector index is 32 times
the chunk number plus the lane, at most
255. The last byte of a load is therefore
at most 4095 bytes from the row start.
An invalid partial group takes neither
load. At earlier positions the second
vector is zero.

I add the weighted closing distance to
each legal candidate before the warp
keeps the two best assignments. Applying
it only to those two survivors is cheaper,
but discards paths that are close to
both endpoints. The final assignment
for residual chains uses the same extra
cost. At stage zero the initial row has
already been reserved for that chain.
Later, the residual pass has finalized
position zero and published it before
the final position can read it. Both
paths operate on the original costs
and the used set. Changing the ranking
cannot change the requirement that every
channel appears exactly once.

I kept the closeness term of 64. Around
the cycle the four costs are 32, 30, 32
and 24. Across groups I charge 12 on
the rotated links and 3 on same-position
links. A byte is at most 255. Two groups
of cross-links per position give at most
7650, even before accounting for which
stage can have both. The decaying charge
is at most 988. Thus 65535 is unambiguous
as the missing base cost, and four times
8638 plus 118 times 255 is only 64642.
The cost field of a proposal has twenty
bits. The largest possible additional
load volume in the regular extension is
32 MiB per layer, counting full rows on
all eight paths of all 32 chains in
every stage. Chunks where all positions
are taken skip the loads.

## Offline comparison

I compared 31 initial settings including
delayed and full scoring and 80 settings
in a narrower range. Each used the same
eight hidden weight matrices from two
reference models. The host simulator uses
the actual packed row layout, position
index and top-four insertion helper. It
ranks byte distances. I measured savings
using the original distances over 32768
bits. I chose 24 for the closing term
near the center of the high-scoring
region. At the same other settings 27
gave 2.1975 versus 2.1962 in the estimate
but needed another three quarters of a
residual step on average per layer. I
reserved eight matrices from two more
models for checking that decision.

| Order | Matrices | 01 | 12 | 23 | 30 | Rotated | Same |
|---|---|---:|---:|---:|---:|---:|---:|
| Original | First eight | 239.41 | 202.48 | 235.48 | -0.07 | 234.18 | 59.14 |
| Both ends | First eight | 290.67 | 283.85 | 250.84 | 189.30 | 152.49 | 43.05 |
| Original | Held out | 240.06 | 202.61 | 236.12 | 0.52 | 233.84 | 59.07 |
| Both ends | Held out | 291.04 | 283.76 | 251.06 | 190.10 | 152.46 | 42.11 |

I applied the 32.37, 29.60, 31.56, 22.68,
36.68 and 8.57 coefficients from 3d0960da
in that order and divided by 16384. Modeled
savings rose from 1.85029 to 2.19777 W on
the held-out set. The minimum paired gain
was 0.34084 W. The 32, 23, 30, 0, 120 and
28 weighting in the greedy objective instead
falls from 210.903 to 183.888 saved bits
with a divisor of 233. That weighting favors
the cross-links that this change sacrifices.
These are competing estimates. If the first
one holds at three TOPS per watt it would
give about one TOPS before the extra cost
of selection, or roughly 5.5 ms per trial.
The second predicts a regression. The
actual board, clocks and elapsed time will
decide whether the trade is useful.

## Safety and verification

I extracted the new candidate cost expression
and the residual byte scan from the kernel.
Against an independent scalar sum I checked
33292288 entries with both byte extremes,
randomized masks, all slots, all 32 stages
and both ends of each row. I compared the
full sorted four-element result in each
residual case. Bounds and undefined behavior
checks were enabled.

All 262144 regular proposals were complete
in the simulation. Of 512 stages, 97 needed
residual work on 413 assignments and 15
positions required a free-row scan. I
checked uniqueness and coverage of all
4096 source and destination indices in
each case and reran twelve synthetic stress
cases. All five injected errors were caught.
I then applied all sixteen generated orders
to the independent CPU repack. The two
output logs matched those from the control
byte for byte. Eight standard inputs, six
activation prefixes, three independent Rust
outputs and 512 reference digests matched.
I ran all 73101 admission cases as well.

The original 55 kernels from 8f1f10ea
matched byte for byte with CUDA 13.4.92
and 12.8.93. The additional potential scan
is unchanged. The selection uses 62
registers, up from 60, and keeps 18432
shared bytes. On 13.4 it grows from 7976
to 8224 instruction slots and on 12.8 from
7992 to 8240. Both versions have zero local
and stack bytes. This check covers the
compiled allocation and indexing. Only
the official run exercises inter-block
synchronization on the H100.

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
