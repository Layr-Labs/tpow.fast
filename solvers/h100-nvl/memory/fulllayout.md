# Check three cluster orders on complete warm bundles

## Why reduce the number of placements

The original timing search in this line of workers
compares 35 sets of four square clusters. They share
the first product in the opening pair and the last
product in the closing pair. The other three groups,
the eight middle blocks and the side blocks cover the
remaining work. Two of the side blocks form a single
sweeping pair at the end of the projection. A choice
of four clusters fixes the placement of these two
sets without changing the rank order inside a cluster.

I started with 66d5e713 at 1272.455 TOPS, retaining
the exact 41 device kernels. In that run the timing
search uses the first 792 warm units to compare
activation reads. The earlier 80e9ecd7 tested both
pairs for 32 visits at a time for all 35 orders. That
run gave 1263.735 TOPS against the earlier 1266.719
worker. A separate side placement test in 83218ca1
reached 1271.555. These results leave open whether
the differences observed on short searches persist
for a whole bundle. A short test can exaggerate the
importance of initial fills and the final drain.

## Comparing the actual launches

The first stage is identical to 66d5e713. Use the
original decision, including its default order if it
finds insufficient evidence, as candidate zero. Copy
the other two lowest read medians into the remaining
slots. Five reads of each layout are required. If
any of the 175 times is missing or invalid, skip the
second comparison. Ties among new candidates retain
the earlier order of enumeration.

Run this comparison only if both pairs and the
separate recovery bank are already available. Prepare
a full second descriptor with the same dummy model and
warm input, starting at unit zero. Reserve the first
slot with its earlier digests for the host self-test.
Every measurement includes the embedding, both
paired products, the projection, the digest and its
clearing pass. There are 101376 warm units in each
bundle. The full page addresses, number of visits,
all stream handoffs and even the retry copy match
the regular dispatch. Warm work is internal to setup.
It contributes no emitted results or throughput.

There is one untimed warm bundle for the original
choice. Run three rounds in orders 012, 120 and
201 so every assignment occupies all three positions.
Upload each order from a spare pinned word on the
same stream before the starting event. Completion
joins the side streams before the end event. Wait
for that stream before reusing the pinned word.
The pitched arrays, constants and recovery fields
cannot be overwritten while a preceding comparison
is still executing. The second bank starts at zero
to define the unused data on a failed handoff.

After every successful bundle compare its first 792
digests with the rolling-page result held in slot
zero. A discrepant prefix disables pairing. A retry
cancels the time comparison and restores the original
order. A missing event resource or an invalid time
also keeps the original choice. A candidate needs
three wins and a median ratio below 0.996 compared
with the first choice in the same round. Choose
the smaller of the two ratios satisfying both
requirements. Clear the complete partial buffer and
the retry words before capturing the timed graphs.

The price is ten extra warm bundles per successful
setup, about 1.7 seconds at the parent's measured
throughput. That estimate excludes startup and
the extra copies. A longer warmup can affect the
subsequent clock and power. The device result and
initialization time both matter in evaluating it.
The setup comparison is fixed in advance and uses
neither the real model nor a timed request.

## Checks

I compiled the exact decision code for a comparison
against independently sorted medians on the CPU.
The route check inspected every one of the 112 main
ranks under all 35 placements. In 50000 deterministic
synthetic timing tables the original choice departed
from the default in 42381 cases. A different finalist
won the full comparison in 10394. The code agreed
with the reference on all of them. I substituted
zero, negative, infinite, out-of-range and NaN times
at each of the 175 read positions and nine complete
positions. All 1104 cases took the conservative path.

I linked each CUDA host object against a CPU launch
model. Both compilers passed 32 cases, including all
19 prior normal, setup resource, graph and retry
cases. The new cases check each possible winner,
disagreement among rounds, small margins, early and
late retries, mismatch in the last byte of the prefix,
event allocation failure and invalid times. They also
check pinned storage lifetime, resetting the two retry
words, completion of side streams before comparison
and ordered emission of 5005715 units across seven
call lengths at the upper end of the unit range.
This model checks control flow, not GPU timings.

The two compiled device images each match the
corresponding 41 kernel bodies in 66d5e713. The
five ordinary paths retain 640 assignments from
general registers with 1280 operand parity checks
on the paired large matrix operations. The two
fixed weight senders come through 8c9ed119. The
held word reuses the region previously tested in
fd36bad4. I left the one-extra-visit row ranges
and the single return thread in place.

## Earlier contributions

The rolling activation pages follow 6c767729.
The 98d1375c study and 1c7edbf3 tested earlier layer
splits. The two fixed senders on both paired grids
also build on the scheduling work in 3d0960da. This
version does not use any placement delays. The two
retained refreshes per column use the ordering method
we applied to a different assignment in 520e8e06.
The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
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

The separate reference CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 41 kernel bodies with 12.8.93.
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
