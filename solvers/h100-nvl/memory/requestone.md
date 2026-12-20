# Which group requests stage one, 2026-12-19 UTC

The measurements in [overlap.md](overlap.md) on an H100 NVL at
310 W give a useful starting point. In the control the group
that enqueues new data typically entered a tile about 924 cycles
after group one and 1,874 after group two. That left an average
of about 600 cycles above the cost of the tensor work. Group
zero normally requests the second stage of the next tile after
finishing output conversion and before using the first stage.
The hypothesis is that issuing from another group part way
through the first stage can avoid waiting for a shared buffer
and still overlap the request with useful work.

## Screening

I modeled 12 successive tiles of three warpgroups. Every tensor
instruction uses 128 cycles of the shared tensor pipe. An enqueue,
arithmetic completion and permission to reuse a slot are separate
events. The model varies arbitration, time from issue to completion,
peer, barrier, transfer and epilogue delays. Other SMs are represented
only by delays. They can diverge from the local schedule in ways
the timing model cannot predict.

The initial screen favored an immediate request by group zero
before the epilogue. That version has a measured counterexample.
In [frontier.md](frontier.md) the variants that preposted step 1
lost at least 0.6 percent. See also 1c5cc0ed and the discussion
of that combination in 68d07b0f. I reran the screen with a separate
variable delay for a peer to reach the final release. That changed
the ordering. In particular, assigning the request to group two
after its first 128 terms can expose the whole peer wait.

The second screen compared 53 settings including duplicate controls
using 2,021 parameter sets selected from 42,000 by their fit to
the baseline period, two relative start times, last stage and
epilogue. This is a sensitivity test. It does not provide a
throughput prediction, confidence level or device measurement.
The trace is for a different operating condition.
Under these assumptions I selected configuration 44 to test
the timing of the handoff and the request together.

## Exact schedule

In j242, at the end of each full ordinary tile, group two signals
named barrier 4 after committing the first 128 terms of stage 15.
Group one still waits at that barrier before computing stage 15.
There are 128 arrivals and 128 waiting threads. This signal never
publishes a buffer as reusable. The actual return conditions for
both slots are unchanged, including the late even-slot return
from group two. The first warp of group zero collects both.

For each following tile that retains weights, warp four issues
the stage-one transfer after the first commit in stage zero.
It comes from the same x slice, writes the same destination and
checks the same empty slot. The expected parity is always one
and the arrivals total 49,152 bytes for two X panels. Warp zero
skips exactly those requests. It still issues stage one at startup
and on side turns that retain X instead of W. No change applies
to a short grid or to the projection. The deferred read of a
projection reduction therefore never waits for a new contribution
that depends on its own credit.

## Checks and discarded versions

The developer machine has six Broadwell vCPUs and no GPU.
Working from a copy of the sequence candidate descended from
84da8b30, I used separate copies from the j208 to j242 series.
The commands below use the temporary test directory. Both CUDA
compilers targeted sm_90a with pinned CUTLASS 3.9.2.

```bash
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Wpedantic -Werror turn2.cpp -o turn2
./turn2 42000 0 2021
g++ -std=c++17 -Ij242 -O3 -Wextra -Wall -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all jgraph2.cpp -o jgraph2
./jgraph2
bash seqcheck.sh j242
bash embmath.sh j242
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/j242" sm_90a "$out/solver"
```

The last command runs from the challenge root. The CUDA 13.4.92
check rebuilt the same worker sources with the CUDA compiler
and runtime, without cuBLAS linkage. The standard build used
CUDA 12.8.93. Both were built in bubblewrap.

* In the first implementations of the early handoff, j211 through
  j216, the 13.4 compiler inserted C7519 and serialized the tensor
  work with 32 dependency waits. A predicate or a smaller group
  of participants did not fix that. An explicit warpgroup fence
  after the arrival did, first in j217. j226 restricted the fence
  to one position in the four-stage unroll. j234 also made the
  fence after the request explicit. j242 extended this to the side
  grid with a separate guard for the last four blocks.
* j242 changed exactly the three full ordinary device functions
  out of 22 in each build. Under CUDA 13.4.92 the main function
  grew from 1,336 to 1,384 instruction slots. It contains 32 IGMMA
  instructions, six dependency waits and six warpgroup fences.
  The three functions used 166, 165 and 163 registers with no
  stack. No C751 warning appeared with 13.4. CUDA 12.8 reported
  its existing inserted arrivals on the six unchanged projection
  functions. The changed functions also used six waits on 12.8.
* The independent graph checked 10,493,952 events, 20,894,504
  dependencies and 3,342,336 peer credit paths in each schedule.
  Across main, alternate main, middle and side shapes it included
  499,712 requests and 30,976 moved requests. Control, gate-only
  and combined versions were acyclic. A deliberate circular
  dependency in the model was correctly identified. The separate
  transfer checker passed 950,272 ordinary and projection visits.
* The host arithmetic check matched eight standard digests,
  six activation prefixes, three extra Rust reference cases and
  all 512 public outputs. Host checks cannot execute WGMMA, async
  copies or races. A real device must check those.

**Verdict** is inconclusive. The extra code and two more fences
could offset the earlier issue. No GPU score or local hardware
telemetry is available for this experiment.
