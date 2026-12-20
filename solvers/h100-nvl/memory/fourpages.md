# Longer ordinary launches with the original projection size

## Hypothesis

The starting point is f135229d at 1261.065 TOPS.
I dropped the paired resets of 2d229a97 and the fixed
columns of df9fcf38. This experiment keeps the parent
arithmetic and sender schedule. The last product and
the first three ordinary products have different
requirements on their output storage. Try different
launch lengths while keeping the same size of the
embedding and the same number of active projection sums.

The public group tests of benbuschmann in c69cf1ea and
0xChqrles in 8b4068ac and fab8bf08 informed the earlier
measurements in layerbatches.md and mixedturns.md. The
older mixed-length implementation was for two-row main
clusters. Here each complete main cluster has four rows
and four columns. Two senders per column alternate by
the slot on every reduction step. A launch is longer
without changing the work done on one tile.

## Splitting a bundle

A full call to the embedding grid produces eight logical
pages. Each holds 12672 units or 202752 rows. The
activation footprint per page is 792 MiB. In the parent,
each page has its own launches during each of the four
sweeps. Combine four consecutive pages into one group
during the first three sweeps. This takes two grid groups
per sweep. Keep each page separate on the last sweep
so the active projection sums still take 24.75 MiB.
The product grid count per full bundle falls from 32 to
14. Each uses one main, one middle and one side launch.
The total for those kernels falls from 96 to 42.

Each full ordinary block now handles 512 visits. This
amortizes setup, the first two weight loads in the two
shared memory slots and the final drain. One ordinary
main grid now has 1319024 multicasts and 4586960 remote
releases. The last four side blocks use four passes of
128 visits, alternating their row order, so they can
reuse activation data on a reversal. The existing final
projection schedule is still 128 visits per full block.

The added cost includes allocating four spare activation
pages instead of one, increasing the total from 7128 MiB
to 9504 MiB. A long product can also accumulate more
imbalance between clusters and expose more address or
cache pressure. I compared grouping two pages and four
pages before choosing the longer interval for the ranked
test. The decision was made from static costs.

## Rotation and short calls

Let P count logical pages rounded up, including a possible
partial page. Divide by four and round up to get the
number of occupied groups. One more slot makes a ring.
Before the first sweep all inputs occupy consecutive
slots starting at zero. For every product, visit groups
in the same logical order, writing each output into
the slot before its input. At the start of the sweep
the destination is vacant. At every later step its
previous occupant has already been consumed. The
previous sweep completes before the next starts.

The projection reads each logical page in its original
order. Find its group and its offset inside that group,
then apply the three rotations to the group slot. The
pointer to partial results uses the original page index.
The digest, copy, clearing of partial sums and delivery
to the caller stay unchanged. Model setup still uses
the spare page just beyond the input before the first
hidden product.

For an incomplete final group the number of visits is
the smallest t covering the remaining units with 96 per
visit plus another 12 per four visits. The last four
blocks of the side grid use the largest multiple of
four no greater than t. The full value of t sets the
row offset. For t below four, those blocks have zero
visits and issue no requests. The other blocks have
already covered the valid rows. This works over page
boundaries because 128 is a multiple of four.

## Verifying the arithmetic of the addresses

Four full pages span 3321888768 bytes. The fast
intra-group offsets remain unsigned. Top-level page
addresses use size_t. The independent physical check
enumerated 207618048 output vectors, each 16 bytes.
It checked that each landed in the expected band,
panel, swizzled subpanel and row and filled each
position exactly once. Of those vectors 73400320
had offsets above the signed 32-bit limit. Both
halves of the embedded eight-page buffer agreed with
the group-relative and the final page-relative views.
Five intentional address corruptions were detected.

The layout replay tested 35 assignments of the main
groups, normal and portable cluster widths and all
positive ordinary lengths through 512. I compared
1214438400 output positions and 544874496 transfer
requests with independent coverage and retained data
checks. There were 28 negative controls. The complete
ordinary dependency model passed 4873344 reuse checks
including the transition at the previous end of a
grid. Projection passed 1217664. The stream and slot
test replayed 811008 settings and ten corruptions.
Six scenarios per compiler in a test of the actual
compiled host calls checked every grid width, source,
destination, length and partial output offset.

CUDA 12.8.93 and 13.4.92 each matched 30 of the
parent's 34 device functions. The ordinary main and
middle launch bounds and the generated code of both
full side kernels changed. On the 13.4.92 build the
ordinary main, middle and side repeated sections use
465, 454 and 548 instructions. All 1536 multiply-add
register pairs checked in the twelve hidden functions
used opposite parity on both builds. See longordinary.md
for the two-page comparison and the independent tests.

## Credits and unchanged work

The sender study in f135229d followed the two-supplier result
b3b59f7d of 0xChqrles. Its rotating version is unchanged.
The earlier two-row integration and model search were in
6afb50d7 and 78c996c2. The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. Here every rank has a 12 KiB X transfer.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The inherited selector adapts the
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
