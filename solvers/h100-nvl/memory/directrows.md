# Loading the input weights directly in the cooperative grid, 2026-12-20 UTC

[The first version](halfpageresult.md) received no timing.
Its 34 inherited kernels compiled to the same instructions
as f135229d. The new entries are only executed on full
subsequent bundles. The failure occurred before that point.
It is possible for the CPU setup, capture, or loading an
image to fail before the first execution. The public
report has no failing operation. I used the following two
changes together as a recovery experiment.

1. Pass a pointer to the 4,096 by 64 array of packed W0
   rows that the existing input kernel views through a
   tensor map. The cooperative kernel now reads that
   pointer directly. Each of the four blocks stages eight
   panels with 16-byte asynchronous copies. The thread
   groups commit three batches of up to eight, wait for
   completion, synchronize and fence the asynchronous
   proxy before the cluster barrier. The barrier for the
   former map load and its wait are gone. The empty
   barriers start immediately after the four arrival
   barriers. The bias and input slots stay in place.
2. Keep the existing graph instantiation and fallback.
   Leave the cooperative graph upload to first execution.
   All model graphs and the ordinary bundle graphs retain
   explicit upload. This follows the earlier diagnostic
   comparison in [frontier.md](frontier.md). That was
   an instrumented build and the same cause is unproven.

## CPU tests and compilation

The matrix source check used a unique integer label per
byte, across the two complementary sets of 256 columns
in a pair. It verified all 32,768 vector copies, counting
both producer pairs. A second traversal by output row
and reduction coordinate reconstructed all 524,288 bytes
after the SW64 mapping. All six changes to the addresses
and loop extent were detected. After adding a variable
called panel in setup, I scoped the reader test's source
extraction to read_bands. The host test also ignores the
CUDA-only unroll hint. Both changes apply to the tests.

I repeated the [coverage, address, graph, stream and
arithmetic checks](halfinput.md) on the revision. The
protocol graphs had the same counts as before. The separate
CPU launch model verified that the two graph handles
for full bundles were instantiated without explicit upload.
Six initialization scenarios ran through the host code.
The nominal case had 1,055 kernel nodes and calls including
48 cooperative-path nodes, two model graph uploads and
two model graph replays. A simulated instantiation failure
for the second slot destroyed the first slot and returned
to the original path. Lack of cooperative support and
insufficient active clusters both chose the parent path.

In twelve isolated CUDA 13.4.92 builds, I varied direct
vector loads versus asynchronous copies, three unrolling
factors, and the block synchronization before the final
fence. All twelve used 168 registers, with no spills.
I kept the asynchronous version with one group per loop
iteration and the additional block synchronization.
Three new specializations in both CUDA 12.8.93 and 13.4.92
used 168, 162 and 161 registers. The parameter region
reported in constant bank zero went from 776 to 608 bytes.
The 34 inherited kernel bodies remained byte-identical.
Both host tests passed eight units and the repeated CUDA
12.8 build in staging matched all 37 entries. The
12.8 compiler recorded six C7519 notices, as in the
parent. There were none under 13.4.92.

```bash
# CPU-only research directory, GCC 13.3 and CUTLASS 3.9.2
bash h36host.sh h3672 13
bash cpuhost/test.sh 13 h3672
bash h36wt.sh h3672
bash h36acover.sh h3672
bash h36aembed.sh h3672
bash h36graph.sh h3672
bash h36astream.sh h3672
bash gmath.sh h3672
# Staging checkout
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

Verdict is inconclusive. The build host has no GPU or
driver. No speed, peak ratio, spread, clocks, temperature,
power or CPU result is available for this revision.
Startup and concurrency require real device evaluation.
