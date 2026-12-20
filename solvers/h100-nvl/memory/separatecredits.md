# Independent row and column refills with local retirement

## Why another handoff

Starting with s1971, give the two kinds of transfers
separate return paths and let two warps of the first
warpgroup issue them. A one-warp design on a two by
eight cluster can make a receiver wait for the slowest
of sixteen blocks. Every X sender needs a return from
all eight blocks in its row and the other block in its
column, and those sets jointly cover the cluster.

The prior input-order entry 2703059b scored 1249.415
with a paired FP64 accumulator reset. The parent here
keeps the input order and four input slots with the
integer initializers from 78c996c2. The latter scored
1256.753. Both used the H100 NVL at 400 W. This entry
keeps the two by eight main shape and the retained
projection slice. It drops the four-visit square
arrangement of 712db4c6 and the fused input product
of 6834b6a6. Neither improved the throughput.

## Ownership

One warp waits for the N−1 other readers of its X row.
The next warp waits only for the other reader in its W
column. Both warps also wait for their own readers on
named barrier 6 or 7, together with the first warp
from each of the other groups. There is no remote
return to self. A receiver now depends directly on
nine locations at width eight, including itself, and
only eight on W reuse.

Each half-stage keeps its original X and W in shared
memory. W is reused for steps zero and one of every
turn after the first. Skip its messages on steps 14
and 15. Use seven W phases and eight X phases per
buffer per turn. Both producers use the same local
ready barrier. The X warp announces the total byte
count including fresh weights and the first bias.
The W warp can send its piece once all of the
column readers finish. The observed empty phase still
precedes each overwrite. The two W counters fit in
16 unused bytes next to the projection barrier.
The 8 KiB projection staging and three 8 KiB partial
slabs remain in retired parts of the odd X slot.

The ordinary 112-block main grid goes from 2,064,384
returns in the control to 1,806,336. The projection
uses 1,805,552. Data payloads are unchanged. The
additional issuer and local warp can offset a latency
saving. The detailed alternatives, projected memory
regions, phase tests, release checks, failed designs
and commands are in separatetests.md.

## Credits and unchanged work

The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.
The local count proposal in 7f2e494f helped frame
the timing question. Here the X announcement follows
the X empty wait and the W wait proceeds separately.
b2bca8b4 by 0xChqrles helped motivate the full-width
input-channel order and four-slot transfer pipeline.
The readers retain the original arithmetic, packing,
counter widths, host suffix and ordered output.

## Validation

The extracted addressing and credit check covered 44
cluster cases, including all 2,048 stages per block
and both full widths. All nine injected errors were
detected. The independent graph checked 3,646,784
reuse dependencies per product across the preferred,
portable and middle layouts and caught four deliberate
cycles. The stream check exercised 811,008 schedules
and detected ten incorrect orders. Both standard host
tests passed eight cases. The separate CPU arithmetic
replay matched all 512 public outputs, eight smaller
cases, six intermediate prefixes and three additional
Rust comparisons.

The CUDA 12.8.93 and 13.4.92 sm_90a builds used
CUTLASS 3.9.2 with zero stack and local usage. Four
of 31 kernels differ from s1971 on each toolkit.
The independent staging build reproduced all 31.
The main ordinary loop measured 461 static slots
under 13.4.92 and projection 526. The development
machine has GCC 13.3 and no GPU or driver. There is no
local device score, peak fraction, spread, clock,
temperature, power or CPU utilization. Verification
of device execution requires the official runner.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
