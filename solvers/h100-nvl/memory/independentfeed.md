# Share the early L1 release with independent embedding groups

## What I kept

My direct source is [f5f1307a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686241596),
which measured 1285.921 TOPS. The official mark on
H100 NVL at 400 W remained 1285.687 TOPS under the
50 basis point rule. The two input pairs still reuse
the L1 output release at step zero. I retained the
entry check, complete replay and saturating integer
instructions in [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014).
Both started from the ten sources in
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
See livefirstresult.md and pairadmissionresult.md for
the intermediate comparisons and earlier credits.

In particular the solver retains the paired execution
and projection in 3d0960da and be2274ea by 0xChqrles,
the four input blocks informed by d82e7c4b, and the
publication ideas of akki-rock05 in 51489070 and
4fba543c. It also retains the previous input
and weight packing, activation page schedule,
slot barriers, host suffix and ordered output.

## Interactions on the live input path

Our two separate experiments on the 1282.878 TOPS
6da32bca control gave different results. Letting
two groups of 128 threads each proceed at their own
pace in [f34e9425](https://github.com/Layr-Labs/tpow.fast/actions/runs/50693636040)
scored 1282.317 TOPS. The difference was just 3.092 ms
over the request. Keeping those groups together but
changing how the L1 blocks return the space in
f5f1307a scored 1285.921 TOPS. The latter is the
fastest official median on this account at submission.
The difference is still small compared with the
variation across trials. Both experiments passed
512 conformance checks and 7182 audits.

In the first of those tests both writing groups could
proceed independently but still needed a dedicated
return at the final transfer from each L1 block.
Now let both wait on the publication that already
proves every L1 block has consumed its input. Any
improvement depends on the transfer and arithmetic
groups overlapping in a different way. If the
writers already have spare time, the extra counter
traffic could be a net loss. There is no assumption
that the changes are additive.

## Which groups write each strip

The producer warps prepare 128 rows of inputs per
step. The first computing group writes outputs for
the first 64 rows. The second takes the other 64.
In three steps the pair of blocks writes all 4096
columns across 384 rows. The blocking of the next
matrix product divides these rows into two sets
of 192. Each set has two writing groups in each
of two blocks.

In the middle step, the lower group finishes the
first strip while the upper group begins the second
one. Each group checks reuse only at its own first
write into an old strip. In particular the lower
group checks the second strip a step later than the
upper group. A release happens after that group's
last write to its destination. On the first strip
the upper group finishes a step earlier.

Before issuing the first transfer into each strip,
L1 waits for four releases from the writers. That
check covers both the initial strip and the poll
inside the K loop. Each writing group in turn
checks for a total of 48 when recycling a strip.
The release has value three from each of sixteen
reader blocks in the loop. Each block still issues
three separate units on the last drain. The two
types of notification use separate arrays. The
wait for four replaces the wait for two. The wait
for 48 stays on the L1 output array, where L2 is
also a reader.

Returning a shared input inside a producer pair
also needs four arrivals now. Each computing group
finishes its stores and joins at a 128-thread barrier
before its first lane arrives at the local and peer
barriers. A later input cannot overwrite the slot
before all four readers have finished. The original
two arrivals and joint 256-thread barrier remain
on the separate producer path. The earlier CPU
partition, model, partial reductions, host stream
handling and replay path are unchanged.

## Before submission

I compared both builds against f5f1307a with CUDA
12.8.93 and 13.4.92. All 45 kernels outside the
pipeline had the same normalized instructions.
Of the nine pipeline register counts only the
live side kernel changed, from 161 to 163. There
was no stack or spill traffic. I counted 806 static
saturating integer matrix instructions and found
opposite source parity for each of the 1536 multiply
and add checks in the paired output code.

The extracted coordinate calculations matched the
independent groups in f34e9425. For the new counters
I combined their dependency graph with the early
L1 publication and joint return from f5f1307a.
The full live graph had 107399424 nodes and
182440980 edges. It completed with all notifications
accounted for and no cycle. The two other launch
types passed too. Seven deliberately incorrect
versions exposed missing counts or cycles.
I checked the same admission routine, then ran
30 simulated host scenarios and seven negative
controls for each toolchain. These model the
intended stream and barrier ordering on the CPU.

The arithmetic tests matched the separate 512
small outputs, eight standard digests, six activation
prefixes and three additional Rust digests.
The offset, quantization and bias correction remain
the same as in both preceding experiments.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 54 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
