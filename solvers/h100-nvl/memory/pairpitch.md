# Place both weight pairs 48 MiB apart around one activation ring

## Why one ring is enough

I read the H100 NVL placement experiment
in [0xChqrles's PR 858](https://github.com/Layr-Labs/tpow.fast/pull/858).
The author reported changes of several TOPS
when changing the separation of the hidden
weights and exchange buffers at a fixed
clock. Their working model had a 48 MiB
period and their implementation reserved
96 MiB for both pairs and two distinct
rings. That submission also changed the
number of grids, scratch storage, startup,
CPU timing, graphs and synchronization.
It scored 1297.471 TOPS in full.

I kept the 32-grid [regular L3 worker](regularproducerresult.md).
I only change allocations in tpow_init.
I give the weight pairs the same relative
positions in a putative 48 MiB period and
put one 9 MiB ring between the two pairs.
The device code, CPU policy and the entire
timed run method are unchanged.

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

The first two controls have identical source
and differ by 3.174 TOPS. I checked the ten
source hashes and official archive for
[dadon's PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880)
as well. Its result improves on my best
median by just 0.167 TOPS. Its changes to
channel selection, the middle clusters and
graph dispatch are outside this comparison.

A 4.46 TOPS gain like the one reported for
a single memory move on one development
machine would save about 24 ms near this
baseline. I need about 28.1 ms saved on
8f1f10ea to reach 50 basis points over
1299.391 TOPS. I do not assume the reference
machine and the official machine map the
addresses the same way. The regular spacing
is the hypothesis under test. CUDA does
not specify a mapping from these offsets
to cache sets. The unmodified layout may
already avoid much of the interference.

## Layout

| Contents | Begin MiB | End MiB, exclusive |
|---|---:|---:|
| W1 | 0 | 16 |
| W2 | 16 | 32 |
| Main activation ring | 32 | 38 |
| Input or supplemental ring | 38 | 41 |
| Unused space | 41 | 48 |
| W3 | 48 | 64 |
| W4 | 64 | 80 |

The existing parameter checks require four
4096 by 4096 byte matrices. For a hidden
layer numbered l from one to four I take
the quotient of l minus one by two as the
pair number and the remainder as the
matrix within the pair. The static check
requires the first two matrices and both
ring components to fit below 48 MiB.
Every nonzero offset is a multiple of
2 MiB. The allocation adds 7 MiB to the
sum of the individual sizes on the active
pipeline. It is 16 MiB smaller than the
two-ring allocation in PR 858.

When reduced modulo 48 MiB relative to
the allocation, the first two matrices
cover the interval from zero to 32 MiB.
The last two cover the same interval.
They are separate in actual memory.
During each pair the 9 MiB combined ring
uses the next interval. A rotation of all
the offsets preserves the relative
disjointness in this model.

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
Seven injected errors failed, including
overlapping weights, a misplaced ring,
a bad counter offset and an overlap in
the projected intervals. These tests check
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
