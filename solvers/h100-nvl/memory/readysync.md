# Sharing ready checks between lanes, 2026-12-20 UTC

The reference is [f135229d](slottedweightsresult.md). All
twelve warps currently await each transfer. Only the producer
has an additional wait on a returned slot. In the 112 main
blocks of a full product try giving the ready check to one
elected lane in each warp, to one full warp in each group of
four warps or to one elected lane of that warp. Afterward
have the participants meet using a warp sync or a separate
128-thread named barrier. The last two designs could reduce
the number of dynamic warp wait instructions by a factor
of four. The extra barrier may cost more than those checks.

These designs keep the producer wait, release gate, remote
arrivals and copy completion counts unchanged. The warp
choice depends only on the warp's index within its group.
In w55 the branch on that choice is warp-uniform. The
retry branch on the result of the acquire is still general.
See the [PTX synchronization instructions](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-bar)
and [mbarrier waits](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-test-wait-mbarrier-try-wait)
for the ordering being considered. No warp gets a successful
wait on behalf of another group. This avoids coupling a
producer waiting for an empty slot to the third group's use
of a following slot before releasing the first.

## Development builds

```bash
python3 w54gen.py
python3 w55gen.py
for i in {5485..5583}
do
    bash fprobe.sh w$i 13
done
python3 b33scan.py single/w{5494,5548}-13/asm
```

The development host has CUDA 13.4.92, CUTLASS 3.9.2
and no GPU or driver. The isolated sm_90a probes
instantiate both full 4 by 4 kernels. The first 51 tests
vary how many threads acquire, the warp, the named
barrier range, branch style and whether to specify the
suspension hint. There were 38 with spills. Of the 13
remaining cases, w5494 minimized three times the ordinary
four-stage loop length plus the projection length.
The two loops have 520 and 579 static instructions, up
from 465 and 528. They use 165 and 162 registers.
Here warp one within each group waits, then all four
warps synchronize on barrier number group plus one.

The second search tried 48 combinations with an explicit
warp-uniform branch to skip the acquire. Eight had spills.
The best weighted loop lengths were 519 and 583 in w5548,
at 165 and 161 registers. It also uses warp one. Even
among the successful builds these are substantial
increases in the non-producer section. No change in
dense operation count. The shorter waits alone do not
establish an advantage. Reject both sets before full
worker work. There is no measured throughput, peak
percentage, spread, clock, power, temperature or CPU
usage for these probes.
