# Queue the next even L1 step before returning the odd slot in group one

## Motivation

The first product has three warpgroups per block,
two shared data slots and sixteen steps per visit.
The issuing group zero has several duties after the
commit, including credit checks on the live inputs.
Group two already takes even and odd steps together.
Group one instead waits for its entire queue at the
end of every step. I want to test allowing it to
advance a little earlier on the steps where group
two is draining its queue.

There is an earlier attempt in [frontier.md](frontier.md)
on a different schedule. The compiler reported C7511
and C7518 and used the stack. I revisited the idea
because this version has an independent first layer
specialization and a loop in which the first two
steps, the boundary between the two input sweeps
and the final two steps have been separated. The
first and last steps need no additional branch
inside the repeated pair. There is also only one
commit per step on the live path.

The paired steps can reduce the time the matrix
pipeline spends waiting to see a new instruction.
They can also postpone the return of a shared slot
when a transfer is late. Neither the instruction
counts nor the order model alone can settle which
effect is larger on H100 NVL.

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

The two control medians span 3.174 TOPS. At a
leader score of 1299.391 even the faster one would
need to give up another 30.1 ms per measured call
to clear the promotion step. The slower 7f8f9354
is a caution about delaying requests while trying
to overlap the previous step. The request location
here stays exactly where it was.

## How the queues work

All three groups issue the same eight matrix
operations on the same addresses for every step.
There is one commit for the eight instructions.
Group zero still requests the next step before
computing the present step. It drains to zero
and collects the returns on both slots. Group
two still takes the pairs from zero and one to
fourteen and fifteen. Group one uses the new
order below only for the routed first product
with the CUDA 13 peeled schedule.

| Steps | Group one behavior |
|---|---|
| 0 | Finish, report the even slot |
| 1, 3, 5, 7, 9, 11, 13 | Leave the odd step in flight |
| 2, 4, 6, 8, 10, 12, 14 | Commit the even step, wait for the odd step, return its slot, then finish the even step and return its slot |
| 15 | Use the original stagger, bias reads, full wait and odd return |

For an even step t in the third row of the table,
a wait allowing at most one outstanding commit
ensures the preceding odd step has finished. The
return uses the offset for t minus one and slot
one. The helper adds the eight bytes for that slot,
giving the same pointer as the original return.
The ordinary zero-depth wait then protects the
even slot. The alternate four-instruction commit
setting would instead wait for at most two commits
to remain. No output reads an unfinished accumulator.

## Why this need not block the next transfer

Consider odd step t before fifteen. The first
warp of group zero can request step t plus one
before it contributes its return for t. That
request awaits the return of even step t minus
one. Group one already completed t minus one.
Group two can return t minus one once it has
committed t and waited for the older work.
It does not need t plus one to do so. Hence the
extra condition on group one's odd return depends
on an issue whose prerequisites are available
before that return. The role of each multicast
sender is unchanged. The receiving block itself
is in the return mask as before.

At the two input boundaries the elected lane
still observes the last transfer of the sweep
before releasing the input and checking for the
next half. The rendezvous at fifteen cannot
prevent the preceding odd return at fourteen.
The publication of the previous row stays at
step zero and the wait for the output page
stays at thirteen. These are separate from the
shared operand slots. No launch, input producer,
fallback or host protocol changes.

## Checks

I compiled the extracted queue logic with modeled
matrix completion, and the original release helper
with host recorders for synchronization. I checked
the block and lane mapping of every participant,
the paired and ordinary paths, the compiler guard,
the other opening role and both commit sizes. The
model recorded 491520 per-thread release calls
and 28672 deferred odd steps. The first warps
still supply exactly 96 participants per local
gate. I checked sender and recipient masks for
sixteen ranks, both slots and both roles.

I then used the recorded return points in a
dependency graph of a complete cluster over one
to 32 visits. Randomized topological traversals
covered 1351680 events and 8825344 edges, of
which 1475584 were dependencies on returns.
Nine injected faults were detected, including a
missing local return, wrong phase, a circular
dependency, premature completion, and a wrong
address for a deferred odd step. The graph checks
the local ordering with available external inputs.
It cannot model matrix timing or GPU scheduling.

## Code generation

I compared nine small builds, including explicit
extra fences, changed branch order and shorter
pairing intervals. Extra fences introduced four
additional warpgroup arrivals in the native loop.
I kept the full pairing interval and the existing
fences. In the complete CUDA 13.4.92 build the
opening kernel uses 160 registers with no stack
or local memory in either version. The other
54 CUDA 13 bodies and all 55 CUDA 12.8.93 bodies
matched the control. All 1820 inspected mixes keep
opposite input parity.

| CUDA 13 opening function | Control | Candidate |
|---|---:|---:|
| Instruction slots | 4416 | 4408 |
| Matrix instructions | 160 | 160 |
| Warpgroup arrivals | 20 | 20 |
| Zero-depth waits | 20 | 20 |
| One-group waits | 10 | 14 |
| Nonblocking barrier seven sites | 10 | 14 |

These are static sites. The repeated code handles
seven pairs for group one even though it adds
four sites for the partial wait. The branch skips
the original full wait on each deferred step.
I found no forced serialization in this function.

The admission model passed 73101 cases. Eight
standard digests, six activation prefixes, three
additional Rust digests and 512 small regression
cases matched.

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
