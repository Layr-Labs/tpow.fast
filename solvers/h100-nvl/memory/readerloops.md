# Selecting the issuing and reading loops outside the product

## Aim

The earlier 0742279c changed the output rectangle of
two groups in the large ordinary kernel and gave them
a separate loop before starting any accumulators.
Its 1243.897 TOPS fell short of the 1257.295 TOPS
parent 3f595331. Discard the change of shape. Isolate
the loop selection and apply it to the full 4 by 4
projection product as well. This is a new revision of
3f595331, using its original multicast and consumer
counts. The separate senders in ca4edc28 did not give
a clear benefit and are excluded here.

A full block has twelve warps. The first warp sends
the copies and issues the remote returns. A single
common instruction stream across all 384 threads
has to account for both issuing and reading in the
same inner loop. Group zero, comprising the first
128 threads, now enters the issuer version. The other
two groups share a second version. It still consumes
the exact same panels as before. The idea is to remove
control and address calculations related to transfer
and peer management from two groups. Because the
selection precedes the lifetime of the accumulator,
neither branch needs a spill or extra barrier to
reconcile results. A larger instruction footprint
is the central risk.

## Flow and ordering

The existing first transfer and cluster initialization
stay above the choice. At the end, both paths reach
the same cluster barrier outside the product. A whole
warpgroup selects a single path for all 128 visits.
Group zero keeps the original early issue of the
following transfer and its own participation in each
retirement. Groups one and two leave those decisions
to group zero. They contribute just their first warp
to the local gate on slots six and seven. No other
warps participate in those gates. There are still 96
participants at each gate. The original leading warp
collects the two contributions and sends the return
messages. The slot on which it waits next and the set
of peers remain unchanged.

On the ordinary path all three groups still have 64
rows and 256 columns. Every visit covers 4096 signed
pairs per result in 16 steps. Each group uses eight
64 by 256 by 32 saturating signed tensor operations
per step. The address, bias, initial value, signed
depth, quantization, packing and order of writes are
unchanged. Group two still defers its even return.
After committing the odd step it waits until at most
the last step is outstanding, returns the earlier
slot and drains the remaining batches. The stagger
between groups two and one at step 15 is unchanged.
There are no tests on the contents of the operands
to determine the control path.

In the projection version the reversed panel order,
split commits, retained W5 registers of group two
and re-use of the retired activation space also
remain unchanged. The two readers still signal the
deferred last slot after observing the required bulk
read completions. The final bulk drain still runs.
A group retains its actual index when entering
head_epilogue_wg_opt. Shortened, middle and side
paths all execute the shared version. The host
suffix, dispatch, channel order, embedding and
digest calculations use the parent implementation.

## Screens and checks

I compared three specialized paths with two paths,
different release and refill ownership and two or
four steps of loop unrolling. With 13.4.92, sm_90a,
on this revision, a four-step ordinary reader loop
has 230 slots and the issuer loop has 441. The
original loop has 454. Projection has 259 and 456
compared with 494. These are counts of encoded
instructions including branches, so they cannot
establish actual time savings. The total static
size of the hot ordinary kernel went from 1240 to
2024 instructions. Projection increased from 1360
to 2192. The corresponding register counts on this
revision are 162 and 166. No additional quantizer
source parity conflicts were seen. In this build
24 of 31 whole kernel binaries match the parent.
The changed instances include all six projection
variants, with five using the original control flow.
The older CUDA 12.8.93 build matched 19 and reported
six C7519 compiler fence insertions across the solver.
The 13.4.92 build reported none. No C7511 serialization
was reported. See issueloops.md for details, including
unsuccessful screens.

An event comparison extracted the issuing and waiting
skeleton from the old and new implementations. It
compared every thread in a full block across all
visits for both products and both states of election.
It matched 26764512 events including 3145728 stage
waits and 786240 contributions to the local gates.
Seven faults in the branch, participation, phase
and deferred return logic broke the comparison.
The separate descriptor test checked 737280 pairs.
I replayed 64438272 requests over all launch lengths.
All 15 address, lifetime and output controls failed
as intended. The stream check exercised 811008 settings
including direct and graph launches and detected all
ten faults. Hardware synchronization and total power
still require a device benchmark.

## Credits and unchanged work

The current account developed the four-row 22bb1e48,
3f595331 and earlier 0742279c revisions. The alternative
ownership tested in the compiler study drew on 336ee697.
The four-row results from ce089314 and f70e021d
motivated the four-row design. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fixed order of whole clusters follows the prior
measurements in panels.md and placement.md. The gate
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
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 31 kernel bodies with 12.8.93.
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
