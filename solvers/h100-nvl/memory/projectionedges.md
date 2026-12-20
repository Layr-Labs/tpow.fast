## Additional check on projection transfers, 2026-12-20 UTC

I found a missing edge class in the CPU ordering model while
checking the next change to the publication barrier. The
supplemental pair reuses its activation in shared slot zero across
a group of eight visits. The projection uses part of slot one
for its weights, so step 1 has to reload that slot, including
the remote slice from the other block. The CUDA path uses
`transfer<true>` in the projection. The original dependency
model used the regular transfer mask there. The numerical
replay already modeled the reload.

I reran both orientations using the projection mask for every
consumer of the final layer. There are two affected blocks,
256 groups and seven later visits per group, adding 3584 edges.
The regular graph for bedcf080 and ba884d06 still has 166259788
edges. The second graph for the schedule used by ba884d06 and
3011990a now has 167749882 edges. All 90849792 vertices in
each orientation drained. No publication or return count
changed. The checks for missing and duplicate contributions
and a late publication still detected their injected faults.

This correction applies to the model described in
[secondexchangeresult.md](secondexchangeresult.md) and its
reuse in [ringpriorityresult.md](ringpriorityresult.md).
The CUDA code and the previously recorded H100 measurements
are unchanged.
