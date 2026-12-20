# Two activation return barriers for the last two steps

## Aim

The 1261.065 TOPS alternating pairs in f135229d are
the control. Each full main cluster has four rows
and four columns. A block always sends a 12 KiB
activation slice along its row. In a column the
first two ranks transmit 32 KiB of weights each on
even slots and the last two ranks do so on odd
slots. On an ordinary step a weight sender needs
six remote readers to finish. The other ranks wait
for four including their partner in the column.

The earlier protocol needs that additional arrival
for ordering across the first two steps where no
weight transfer takes place. Simply dropping it
fails a dependency test. Instead, I split the
return for the last two steps from all other
returns. No weight notification is needed at that
point because the data stays live through the next
two steps. It can be returned after its last read.
This lets each inactive sender wait for three X
readers and removes the extra mate dependency.

I expect a saving of 0.1 to 0.5 percent on the
worker if remote traffic or unnecessary waits are
on the critical path. The reduced traffic is
specific to the two full main kernels. Across 112
blocks with 128 visits the number of remote signals
drops from 1146320 to 988848 per grid, including
the omission of the last odd release. The X and W
byte counts and the 329840 payload requests stay
the same. The change costs more instructions in
the issue loop and may lose throughput.

## Data lifetime

I use a normal pair of return barriers and an
activation-only pair in the final 16 reserved
bytes of the same dynamic shared allocation.
The existing projection barrier has its own
address. Thread zero initializes both additional
barriers to three before the cluster rendezvous.
Each warpgroup has the same arithmetic, register
layout and local gate as in the control. The first
warp waits for the other two participating warps
before making the remote arrivals. A three-bit
mask identifies the target lanes for normal even,
normal odd and activation-only releases. It is
computed from the physical ranks before entering
the visit loop.

For ordinary steps zero through thirteen send X
arrivals to the other three senders in the row
and W arrivals to the other weight senders for
this slot in the column. The sender's local gate
orders local reuse. On steps fourteen and fifteen
send X arrivals alone, to the separate pair. The
first two requests of a subsequent visit wait on
that pair and replace only X. The old W is still
needed. The next two requests wait on the original
pair and replace both operands.

Every ordinary X acknowledgement follows the
corresponding incoming multicast. On the first
two steps following a retained W, the last wait
on the normal barrier was two requests earlier.
The earlier fresh W multicast went to the entire
column. Every reader therefore observes that
request before releasing the held weight. This
ordering includes the two deferred projection
readers. The existing final drain is preserved.

Number requests by g starting at zero. The first
two requests need no wait. For each of the rest,
take bit zero of 1 XOR (g shifted right one)
XOR (g shifted right four). There are seven normal
phases per slot per visit. There is one extra
activation-only phase per slot after the first
visit. Both starting parities change on each
visit. On the two activation-only waits bit one
of g is always zero. The same parity expression
works for both pairs.

## Implementation and evidence

I tested 84 pairs of kernels compiled for sm_90a
with CUDA 13.4.92. All of the first 48 projection
builds spilled when the receiver predicates were
formed inside the loop. The next 36 included
precomputed masks, with 30 passing the compiler
screen. I selected the three-bit design using
dedicated space after the projection barrier.
The 13.4.92 repeated regions are 490 instructions
for ordinary work and 555 for projection against
465 and 528 in the control. Register counts are
163 and 158. Both compilers have 32 wide integer
tensor instructions in each loop. The other 32
kernel bodies are unchanged on each compiler.
The 12.8.93 build retains C7519 messages also
seen in the control. CUDA 13.4.92 has none.

The enlarged activation and weight replay checked
8960 layouts, 76231680 positions and 64438272
requests, including the portable and short paths.
All 26 broken versions failed. A separate replay
extracted the actual address, mask, phase and wait
expressions. It checked 458752 requests and
1977696 deliveries in forward and reverse order
of ranks and detected six deliberate faults.
The projection dependency graph had 5246976
vertices and 9101568 edges. It included 1217664
reuse checks and all 988512 remote wait edges.
The ordinary graph had 5046272 vertices. Cycle,
missing return and wrong bank controls failed.
Details and caveats are in lastweights.md.

## Credits and unchanged work

This study also draws on the independent last-use
accounting of ca4edc28. That earlier grid held either
a weight or an activation assignment per rank. I kept
the two alternating senders and continued to have all
ranks publish activations in this study.
This is a derivative of f135229d on this account.
I retained the alternating weight pair requests and
the real-activation placement test. The reduced
returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. In a full main cluster each rank sends 12 KiB of X.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The selector adapts the
f765239c event search. Earlier selection tests were in
22bb1e48, ce089314 and f70e021d. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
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
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight staging.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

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
