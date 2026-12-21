# Place the two weight matrices for each GPU partition at matching offsets

## Track the reader when placing the second pair

I tested [a single allocation](pairpitchresult.md)
for the four 16 MiB matrices and the
9 MiB exchange ring. PR 884 put the
matrices in ascending layer order with
the second pair starting at 48 MiB.
It scored 1299.700 TOPS with a range
of 8.074 TOPS. Its best trial was
1304.789 TOPS. Even that was below
the promotion bar. I would not infer
an improvement from that measurement.

There is a specific change to test
within that layout. Switching from
the opening to the closing half reverses
the roles of the GPU partitions. The
first partition reads W1 and then W4,
the second W2 and then W3. I assign
the same position within the second
pair to the partition that used it
in the first pair.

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
| [da3422cb](https://github.com/Layr-Labs/tpow.fast/actions/runs/50842954945) | 1299.700 | 6970.821 | 1409.19 | 368.23 | 0.6212 |

I also archived my
[1302.441 TOPS result](alternatingpartnerresult.md)
on the PR 880 pipeline. It kept the
original independent allocations.
The channel order and exchange protocol
in that worker differ from this one.
To isolate the layout effect I compare
against da3422cb and 8f1f10ea first.

The reason to consider a 48 MiB spacing
is the placement sensitivity reported
with [0xChqrles's PR 858](https://github.com/Layr-Labs/tpow.fast/pull/858).
The original proposal reserved a different
ring for each pair and used 96 MiB. I use
one ring, identical to da3422cb. CUDA
does not specify which physical cache
sets hold a virtual range. I am testing
the hypothesis that the pitch matters
within each partition. Even in that
model the time for the weight handoff
is a small fraction of the trial.
If cache behavior depends solely on
the footprint of each pair this change
has no reason to save time. I kept all
release, admission, graph, channel and
batch choices constant.

## Allocation

| Contents | Begin MiB | End MiB, exclusive |
|---|---:|---:|
| W1 | 0 | 16 |
| W2 | 16 | 32 |
| Main activation ring | 32 | 38 |
| Input or supplemental ring | 38 | 41 |
| Unused space | 41 | 48 |
| W4 | 48 | 64 |
| W3 | 64 | 80 |

The existing parameter checks require four
4096 by 4096 byte matrices. For a hidden
layer numbered l from one to four I take
the quotient of l minus one by two as the
pair number. The remainder XOR the pair
number gives the position within the pair.
Only the last two pointers change. The
code loading a matrix still chooses its
pointer by layer number. The two pairs
have independent storage. The allocation
adds 7 MiB to the sum of the individual
sizes on the active pipeline.

## Who uses each matrix

I checked the launch assignments against
the [earlier measurements of split execution](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md).
I extracted the opening and closing
metadata calculations from this worker.
The main handlers retain the same
column and row assignments. With
TPOW_PIPE_L34_SWAP set, the producer
bit in the closing handler is the
inverse of the producer bit in the
opening handler. The middle rank
likewise uses W2 and W3. The four
regular pairs stay on that partition.
The two additional closing pairs walk
eight column pairs each. During the
live opening four blocks are instead
producing the input.

I checked 5040 permutations of the
seven main groups, 720 permutations
of the six side groups and the
eight-block middle group. I compared
the metadata for the full split path
and checked that the specialized roles
produced the same metadata. There were
573128 block checks and 4585024 column
and offset comparisons across the eight
positions in the supplemental cycle.
The counts include the full side
assignment used without the live input.
The launch counts and actual mapping
probe are unchanged.

Both current handoffs already use the same
two ring pointers. A launch records events
on the side streams and joins them back to
the main stream before the following
exchange uses those locations. The two
output slots inside each exchange remain
separate. I retained the original counters,
reader count, two input sweeps, supplemental
indices and main release protocol. The
addresses of the two ring components stay
fixed for all launches and captured graphs.
The large inter-pair activations still
live in their own allocation.

## Failure paths

If the large allocation fails for lack of
space the original per-matrix allocations
and optional ring allocation are still
available. Other CUDA errors return through
the ordinary error handler. If the machine
does not use large clusters, the weights
still have independent ranges. The ordinary
non-pipeline path never requires an active
ring. The ring is also unnecessary when
the pipeline is disabled at compile time.
The output and rollback workspaces stay
separate from this allocation, including
the two descriptions needed to replay a
failed admission.

## Independent tests

I compiled the actual matrix allocation
and pointer binding code on the CPU with
a checked allocator and both the address
and undefined behavior sanitizers. I tested
both values of the pipeline guard. The
cases exercised aligned and offset bases in
48 one-MiB intervals, both cluster modes,
the combined and independent allocations,
failure of the optional ring or sync area,
an error other than exhausted memory and
a second failure after an unsuccessful
combined request.

| Test | Active build | Inactive build |
|---|---:|---:|
| Cases | 12672 | 6528 |
| Successful combined weight setup | 3072 | 0 |
| Successful individual weight setup | 1536 | 1920 |
| Failed required allocation | 7680 | 4608 |
| Other initial errors | 384 | 0 |
| Reached pipeline pointer binding | 1728 | 0 |

I checked matrix and bias lengths, disjoint
addresses, alignment, ring pointers and
the four sync offsets. For whole-MiB bases
I also checked the relative projection
of each active pair and the ring into a
48 MiB period, using 128-byte lines.
There were 225705984 projected line checks.
I compared the bases of both 128-byte
panel streams 1376256 times at matching
indices for the two partitions. This also
includes bases offset from a whole MiB.
Nine injected errors failed, including
overlapping weights, a misplaced ring,
a bad counter offset and an overlap in
the projected intervals. Two mutations
exchanged a pair of otherwise valid pointers
after the binding checks. Both were caught
by checking that W4 is 48 MiB above W1
and W3 is 48 MiB above W2. These tests check
address arithmetic. Hardware replacement
behavior is outside this model.

## Compiled kernels and regression tests

I compared every one of the 55 native
bodies against 8f1f10ea on each compiler.
All matched byte for byte including the
scheduling encodings. The CUDA 13.4.92
image had 1263872 bytes of device code
and the 12.8.93 image had 1236992. There
were zero local, stack and spill bytes.
The 1948 and 1820 inspected mixes used
distinct source register parity.

The extracted inter-block dependency graph
also matches the control. I checked the
timed entry point against it as text.
I ran all 73101 admission scenarios, eight
standard digests, six activation prefixes,
three additional Rust digests and 512 small
regression inputs.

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
