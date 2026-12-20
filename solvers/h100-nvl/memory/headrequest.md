# Moving the projection request after a reduction read, December 19, 2026 UTC

## Why this differs from an ordinary layer

The [ordinary layer timing study](requestone.md) moved the second
transfer at a tile boundary. In the projection, the second shared
slot also holds three slabs for asynchronous reduction. The next
request must follow all three completed reads, including those
issued by other groups. Waiting for the new weights alone would
leave a data race. The hypothesis here is that group zero can
start the next set of tensor operations while groups one and two
drain the reads, with no additional wait on the common path.

In p274 the first warp of group zero arrives at barrier 7 after
its own read at the end of the epilogue. Group one arrives after
it has issued half of stage zero in the next tile and waited for
its prior read. Warp eight issues both halves, drains its read
and collects all three arrivals. Only then does it return credits
to the row and column peers. Its elected lane waits on the peer
credits and issues stage one, which group zero skips for this turn.
The full two-row grids need activations only. The side path keeps
the general transfer logic. Bootstrap, final termination and
partial-grid behavior stay intact.

## Timing screen

The host event model from the ordinary experiment now includes a
delay for each read and a separate wait. Of 24,000 parameter sets,
the 1,654 nearest to the earlier 50,883-cycle projection measurement
in [frontier.md](frontier.md) were used to compare sixteen schedules.
The selected order, m01, cleared a 100-cycle saving in 938 cases and
lost more than 100 cycles in nine. Moving other waits as well in
m07 increased that second count to 135. This screen can rank
hypotheses only. It models peer behavior as delays, omits power
and cannot predict the clock under sustained load.

p254 tested the m01 order on two-row grids. p266 extended it to
the side. p270 combined the schedule with j242 but changed code
generation in otherwise uninvolved kernels. p274 specializes the
barrier collector at compile time. p275 directly repeated the
credit logic at its new call site and was left out to keep only
one implementation of the peer predicate.

## Checks

Local diagnostic commands in the scratch workspace and challenge
root respectively, with no benchmark overrides or local GPU.

```sh
g++ -std=c++17 -O3 -Wall -Wextra -Werror turnP.cpp -o turnP
./turnP 24000 0 1654 >ptime.log
g++ -std=c++17 -Ip274 -O3 -Wextra -Wall -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all pgraph.cpp -o pgraph274
./pgraph274 >pgraph274.log
bash seqcheck.sh p274
bash embmath.sh p274
python3 ncompare.py j242 p274
TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a "$out/candidate"
```

* The second checker includes the main grid, its portable
  alternative, the middle grid and the side. In m01 the graph
  was acyclic across 10,931,200 events, 21,610,900 dependencies,
  499,712 requests, 3,342,336 peer paths and 93,696 reductions.
  It included 30,988 requests by the new producer. The deliberately
  broken schedule failed as intended. Separate address tests
  checked 950,272 transfers. CPU arithmetic matched 512 reference
  outputs plus eight standard cases, six activation prefixes and
  three additional Rust cases.
* The 12.8.93 build and 13.4.92 compiler check both changed
  precisely the three full projection functions out of 22 relative
  to j242. The CUDA 13 check uses the worker and CUDA runtime
  without cuBLAS linkage. The projection in the 2 by 8 function
  grew from 1,528 to 1,584 instruction slots. It retains 40 IGMMA
  instructions and eight tensor dependency waits. Main, middle and
  side used 162, 162 and 166 registers with zero stack on 13.4.
  The three C7519 insertions on 12.8 were in unchanged partial
  functions. The complete worker passed the standard and tiny
  vector checks and compiled with the sandbox enabled.

**Verdict** remains inconclusive. The additional barrier work and
larger loop may negate any overlap. These checks do not execute
the GPU pipeline. There is no measured score, spread, clock,
driver, power or CPU accounting for this candidate.

## Other designs screened and set aside

The two-row embedding and first product in
[independent.md](independent.md) already lost over five percent
in the zm7 through zm11 comparisons. A new on-chip handoff
would have to change communication costs. The relay experiment
keeps one 24 KiB activation panel on chip per stage and uses a
5.25 MiB rotating global buffer for the other. The 112 KiB stage
holds two activation and two weight panels. On reuse it reverses
their order so the arriving activation does not overwrite the
outgoing one. The final weight must wait for acknowledgment
from the receiving block. The checker caught the original
incorrect placement when the stage changed orientation.

```sh
g++ -std=c++17 -Wall -Wextra -Werror -O3 -fsanitize=bounds,undefined -fno-sanitize-recover=all relay_cpu.cpp -o checkRelay
./checkRelay
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror turnR.cpp -o turnR
./turnR 15600 55 736 >rtime.log
python3 pieces.py
bash onewarp.sh a244 13
bash onewarp.sh a244 12
```

The corrected placement passed 229,376 visits, 458,752 panel
checks, 53,248 model events and 115,456 dependencies, including a
cyclic negative control. Using the order of magnitude of
[Wang's H100 bulk transfer measurements](https://seanzw.github.io/posts/gpu_dsm_bw/),
a 1,240-cycle panel transfer plus 480 cycles for its dependent
weight lost over 100 cycles in 678 of 736 model configurations
for m58. Recompiling without `-march=native` shifted the count
by one, to 679, and left the decision intact. The original build
and a repeat using native flags agreed byte for byte.
This is a timing sensitivity test. No CUDA relay was
implemented. Prior device results for [bulk](peerbulk.md) and
[half-width](peerhalf.md) transfers also argue against this path.

A separate compile experiment, a244 through a253, split N into
128 plus 128, 192 plus 64 or 64 plus 192. This tests whether
a dedicated producer warpgroup fits alongside three consumers,
given the [register check for a single N256 instruction](https://forums.developer.nvidia.com/t/ptxas-says-registers-not-enough-for-m64n256k32-integer-wgmma-after-setting-regcount-from-128-to-200-by-setmaxnreg-inc/366875).
a244 and a245 produced register redistribution instructions
without spills or extra waits on both toolchains. The split
doubled the tensor issue count. The related measured results
in [panels.md](panels.md) and [frontier.md](frontier.md) showed
losses. Without a transfer schedule that can use the dedicated
producer profitably, set this aside.
