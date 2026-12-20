# Two carried panels for the projection, 2026-12-20 UTC

## Reason for another test

In the [alternating-pair run](slottedweightsresult.md) at
1261.065 TOPS, group two sends four 16-byte copies per
lane for every projection tile. The same 8 KiB tile is
needed at all 128 visits of a full four-row block. The
[previous two-row study](registertile.md) selected one
group keeping 16 registers each. A local variant w985
used groups zero and two with two arrivals. Here I use
one and two, leaving group zero available to issue X and
W. Each lane in these two groups uses eight words and
makes its own arrival after storing them to shared memory.

For 120 fixed-column blocks the change removes 124846080
bytes of load requests before caches per full grid. With
L1 prefetch the amount saved beyond L1 can be small.
The local shared writes remain. Try to save 0.1 to 0.45
percent on the worker, with the risk of a higher register
count and a wait by all groups. The [row rotation](rotatedsumsresult.md)
showed no clear improvement and is left out.

## Public comparisons

Three other projection experiments arrived during the
study. I verified the archives and compared all nine
top-level sources with the public commits. The two
variants of the bulk copy by i-habib are identical except
for the stagger step in schedule.cuh. The
[step 14 run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50606139146)
scored 1248.411 TOPS and the
[step 15 run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50606742435)
scored 1251.914. The
[earlier prefetch run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50607109524)
scored 1249.725. These results on a different base do
not establish which transfer works best on this grid.
Keep the original stagger and all cache hints outside
the changed W5 path. No code from those runs is used.

## Repacking and scheduling

No additional packed storage is needed. A 128-byte
swizzle covers each 4 KiB panel of 32 rows by 128 terms.
Group one holds the first panel, group two the second.
On the final visit of the reduction loop, step 15,
the first group of four tensor instructions consumes
the high activation half and the second consumes the
low half. After waiting to depth one and synchronizing
the 128 threads locally, each producing group has a
private retired 8 KiB region at the high address.
Use the first 4 KiB of that region. A proxy fence
precedes the arrival by each lane. The original
one-arrival barrier now needs 256 arrivals. All
groups wait after their independent conversions.

The first four K32 descriptors read from group one's
region and the remaining four read group two's region.
The descriptor step between panels is 512 sixteen-byte
vectors. Short work and single-row clusters retain the
single writer, the original descriptor step of 256
vectors and the original phase. Nothing changes in
the reduction, issue order, reuse gates or last drain.

## Compiler study

I compiled 78 main projection variants with CUDA 13.4.92.
The first 30 tested three ways to distribute eight
1 KiB panels among three groups and three ways to
distribute the two original 4 KiB panels, crossed
with five publication schemes. The next 48 varied
two producers, the wait scheme, load location and
whether the remaining group also fetched a panel.
The screen checked spills, diagnostics, integer
multiply-add source parity and the repeated code.
66 passed, 12 failed the spill or diagnostic screen.

I checked 12 finalists on the middle grid too and
cross-compiled their main projections with CUDA
12.8.93. Of the designs loading exactly the two
panels, I chose one with no group-wide wait after
the stores, allowing a consumer to finish conversion
before it checks the phase. The preceding barrier
protects X reads. The whole-block barrier variant
risks tying all three groups to the last conversion.

The full CUDA 13 build uses 166 and 162 registers
in the main and middle projections. The repeated
regions have 505 and 510 instructions, down from
528 and 519. CUDA 12 uses 165 and 162 registers
with 531 and 533 instructions. The other 32 functions
are identical to the control on each compiler.
Both disassemblies have the two 128-bit loads before
the loop, two shared vector stores to the high X
half and no repeated global-to-shared copy in the
changed kernels. All 34 functions have zero stack
and local usage. CUDA 12 retains the C7519 compiler
messages also seen on the control. CUDA 13 has none.

## Cross-checks

* Host replay extracts the loads, destination and
  descriptor expressions and the actual W5 packing
  loop. Check the original and new paths across 128
  block indices, 29 shared base offsets, three byte
  labels and 17 random input and permutation sets.
  It checked 1187840 descriptors and 1216348160
  bytes against an independent index calculation.
  All nine mutated controls failed.
* The projection event simulation has 5347328
  vertices and 9416512 edges for the seven main
  clusters. It checks 28672 retirements, 86016
  publications observed by readers, 85344 reuse
  dependencies between visits and 42672 following
  odd-slot requests. Removing either of two required
  observations or a retirement edge was detected.
  The original return and cycle controls were also
  detected. The 5046272-vertex ordinary graph was
  rechecked without changes.
* The unchanged request model passed 8960 layouts,
  76231680 positions and 64438272 requests. The
  activation selector passed 35 routes and 13
  negative controls. The 811008 host schedules
  covered 55148544 grid launches and ten corruptions.
  The two host suites passed eight cases each.
  Staging reproduced all 34 CUDA 12 kernel bodies.

The model verifies the stated dependencies. Actual
performance, device progress and conformance need the
official H100 NVL run.
