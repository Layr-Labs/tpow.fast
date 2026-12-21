# Let thread zero return the remote slot in each pair

## A two-block return can use a fixed sender

I read the change from [PR 850](https://github.com/Layr-Labs/tpow.fast/pull/850)
to [vitsalis's PR 885](https://github.com/Layr-Labs/tpow.fast/pull/885).
The new code extends a warp-uniform
path to the last release in a pair of
blocks. The two branches depend only
on which warp is running. It still
selects a different sending lane on
each rank. In the 1 by 2 topology there
is only one possible peer and there
are no local sends. I use that fact
to choose the remote address once
and to let the same thread send from
both ranks.

I apply this only in the opening side
kernel with live input and in the paired
closing kernel on CUDA 13. I start from
the [specialized L3 worker](regularproducerresult.md).
I keep the original two disjoint exchange
slots, the ordinary launch path, the
existing ordering of channels and the
two-layer schedules of that source.
All four-row kernels are unchanged.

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

I checked all ten source files from
PR 885 against the archived manifest
and the archive against the published
hash. Its [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726)
scored 1300.212 TOPS, 6968.075 ms, with
1410.61 MHz, 367.76 W, a 0.1066 percent
spread and no audit failures. I also
checked the last source in the table
which changes multiple things at once,
including who supplies the shared weights.
Those differences make neither score a
direct measure of a paired release.

## Address and synchronization

Both ranks receive the same X panel
and use their own W. The old condition
checks for a common row or column and
then removes the sender's own rank on
this topology. Both ranks share the one
row. Thus the original rank r always
sends to rank r XOR 1. In the original
mapping thread zero has rank zero's
address and thread one has rank one's
address. Only the lane holding the remote
address sends. I map the remote rank
directly with the low bit of the block
number inverted. Only thread zero can
then issue the remote arrival.

The physical slot is the low bit of the
K step. The other bit chooses one of two
generations of empty barriers. The byte
offset from the mapped base is 8 times
the low two bits, with 0 or 16 added by
the caller and 0 or 8 by the helper. The
first warp in each group participates in
gate six for the even slot or gate seven
for the odd slot. Threads 128 to 159 and
256 to 287 arrive. Threads zero to 31
wait for all 96 participants and only
then may thread zero send. The remaining
nine warps skip the work. Neither branch
depends on a condition that varies inside
a warp. The final arrival is predicated
on the thread index.

The same gate protects the last odd
slot of the final projection. The
weight slice for that operation uses
the storage of an earlier activation.
I keep the original wait for the full
projection before the release. A peer
cannot therefore start a replacement
load into storage that is still in use.
Neither the count of notifications nor
their destination changes. There is no
change to the global credits or their
acquire and release semantics.

## Compare four implementations

I tried two explicit uniform branches,
a version using predicates for both
barriers, one branch and two predicates,
and ordinary C++ control flow. I only
changed the paired release and the choice
of mapped rank. These are counts from
the CUDA 13.4.92 compiler.

| Variant | Opening registers | Slots | Closing registers | Slots |
|---|---:|---:|---:|---:|
| Original | 162 | 8064 | 160 | 5032 |
| Two branches | 162 | 8040 | 160 | 4792 |
| Predicates | 162 | 8056 | 162 | 4928 |
| One branch | 162 | 8088 | 161 | 5016 |
| C++ | 162 | 8040 | 160 | 5032 |

I selected the two branches. Static branch
instructions in the closing body fell from
372 to 293 and in the opening body from
178 to 156. The closing body still has
18 pairs of arrive and sync for gate six
and ten for gate seven with a count of 96.
Some of the old control flow reappears
as predicated operations in native code.
Fewer static slots do not imply an equal
reduction in cycles. Even a saving of 50
cycles out of about 50000 per visit would
only contribute about 1.3 TOPS if these
blocks determined the time for both
halves. The four-row groups could mask
all of the change. I use the trial median
to test whether it is visible.

## Checks

I extracted the new inline instructions
and evaluated the comparisons, branches,
barrier operations and remote send for
each of 384 threads, each of four physical
addresses and 132 block numbers. This
covers 202752 thread cases. The checker
counted 50688 gate participants and 528
remote sends. It compared each return
against the original topology rule and
checked warp agreement at both branches.
It rejected five separate errors in peer
selection, sender count, warp agreement,
barrier size and the assignment of the
arriving groups.

After checking that the notification
graph was identical to the parent I
ran both halves at one, eight and 32
grids. The longest opening had 8448
regular visits with 429361152 events
and 734129392 dependencies. The closing
had 8194 visits with 415472640 events
and 726759514 dependencies. All passed
without a cycle or credit mismatch.
All twelve deliberately damaged cases
were detected. I ran 73101 admission
tests and checked eight standard digests,
six intermediate prefixes, three Rust
outputs and 512 reference digests.
These checks cannot measure progress
or timing on real clustered hardware.

Of 55 complete device bodies, 53 matched
the original on CUDA 13.4.92. The changes
are exactly the two side bodies in the
table. All 55 matched on CUDA 12.8.93.
There are zero local and stack bytes.
All 1948 checked register pairs on 13.4
and 1820 on 12.8 retained opposite parity.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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
